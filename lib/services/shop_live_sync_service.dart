import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../firebase_options.dart';
import 'cloud_auth_coordinator.dart';
import 'local_db_service.dart';
import 'web_platform_helper.dart';

typedef ShopSyncTransport = Future<dynamic> Function(
  String method,
  Uri uri,
  Map<String, dynamic>? body,
  String? token,
);

class ShopLiveSyncException implements Exception {
  const ShopLiveSyncException(
    this.message, {
    this.offline = false,
    this.quotaExceeded = false,
  });
  final String message;
  final bool offline;
  final bool quotaExceeded;

  @override
  String toString() => message;
}

class ShopSyncRecord {
  final String key;
  final String collection;
  final String recordId;
  final String payload;
  final bool deleted;
  final int updatedAtMs;
  final String updatedByDevice;
  final int serverUpdatedAtMs;

  const ShopSyncRecord({
    required this.key,
    required this.collection,
    required this.recordId,
    required this.payload,
    required this.deleted,
    required this.updatedAtMs,
    required this.updatedByDevice,
    required this.serverUpdatedAtMs,
  });

  static ShopSyncRecord? fromFirestoreDocument(Map<String, dynamic> doc) {
    final name = doc['name'] as String?;
    final fields = doc['fields'];
    if (name == null || fields is! Map) return null;
    final key = name.split('/').last;
    final map = Map<String, dynamic>.from(fields);

    String str(String field, [String fallback = '']) {
      final entry = map[field];
      return entry is Map
          ? ((entry['stringValue'] as String?) ?? fallback)
          : fallback;
    }

    int integer(String field, [int fallback = 0]) {
      final entry = map[field];
      if (entry is Map && entry['integerValue'] != null) {
        return int.tryParse('${entry['integerValue']}') ?? fallback;
      }
      return fallback;
    }

    bool boolean(String field, [bool fallback = false]) {
      final entry = map[field];
      return entry is Map && entry['booleanValue'] is bool
          ? entry['booleanValue'] as bool
          : fallback;
    }

    int serverMs() {
      final entry = map['server_updated_at'];
      if (entry is Map && entry['timestampValue'] is String) {
        final parsed = DateTime.tryParse(entry['timestampValue'] as String);
        if (parsed != null) return parsed.toUtc().millisecondsSinceEpoch;
      }
      return 0;
    }

    final collection = str('collection');
    final recordId = str('record_id');
    if (collection.isEmpty || recordId.isEmpty) return null;

    return ShopSyncRecord(
      key: key,
      collection: collection,
      recordId: recordId,
      payload: str('payload'),
      deleted: boolean('deleted'),
      updatedAtMs: integer('updated_at_ms'),
      updatedByDevice: str('updated_by_device'),
      serverUpdatedAtMs: serverMs(),
    );
  }
}

class ShopSyncPullResult {
  final Map<String, Map<String, Map<String, dynamic>>> upserts;
  final Map<String, Set<String>> deletes;
  final int appliedCount;

  const ShopSyncPullResult({
    required this.upserts,
    required this.deletes,
    required this.appliedCount,
  });

  bool get hasChanges => appliedCount > 0;
}

class ShopLiveSyncService {
  ShopLiveSyncService({
    ShopSyncTransport? transport,
    CloudAuthCoordinator? authCoordinator,
  }) : _transport = transport ?? _defaultHttpTransport,
       _auth = authCoordinator ?? sharedCloudAuth;

  final ShopSyncTransport _transport;
  final CloudAuthCoordinator _auth;
  bool _busy = false;
  bool _resyncRequested = false;
  bool _cancelled = false;
  DateTime? lastSyncedAt;

  String get _projectId => DefaultFirebaseOptions.currentPlatform.projectId;

  static String _metaKey(String cleanShopId) =>
      'shop_live_sync_meta_v2_$cleanShopId';

  void dispose() {
    _cancelled = true;
  }

  static String encodeDocKey(String collection, String recordId) {
    final encoded = base64UrlEncode(utf8.encode(recordId)).replaceAll('=', '');
    return '${collection}__$encoded';
  }

  static String hashPayload(String payload, {required bool deleted}) =>
      sha256.convert(utf8.encode('${deleted ? 'D' : 'U'}:$payload')).toString();

  Future<T> _withAuthRetry<T>(
    LocalDbService db,
    Future<T> Function(String token) action,
  ) async {
    try {
      final token = await _auth.getIdToken(db, _transport);
      return await action(token);
    } on ShopLiveSyncException catch (error) {
      if (error.message.contains('UNAUTHENTICATED') ||
          error.message.contains('401')) {
        _auth.invalidateToken(db);
        final token = await _auth.getIdToken(
          db,
          _transport,
          forceRefresh: true,
        );
        return await action(token);
      }
      rethrow;
    } on StateError catch (error) {
      throw ShopLiveSyncException(error.message);
    }
  }

  Future<_ShopSyncMeta> _loadMeta(LocalDbService db, String cleanShopId) async {
    final raw = await db.readSetting(_metaKey(cleanShopId));
    if (raw == null || raw.isEmpty) return _ShopSyncMeta();
    try {
      return _ShopSyncMeta.fromMap(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return _ShopSyncMeta();
    }
  }

  Future<void> _saveMeta(
    LocalDbService db,
    String cleanShopId,
    _ShopSyncMeta meta,
  ) async {
    await db.writeSetting(_metaKey(cleanShopId), jsonEncode(meta.toMap()));
  }

  /// Pulls remote updates (incremental after initial pull) and pushes any local
  /// additions, edits, or deletions to `shop_sync/{shopId}/records`.
  Future<({int pulled, int pushed, bool skipped})> syncOnce({
    required LocalDbService db,
    required String shopId,
    required Map<String, List<Map<String, dynamic>>> Function()
        localSnapshotBuilder,
    required Future<bool> Function(ShopSyncPullResult pull) applyRemoteUpdates,
  }) async {
    if (_cancelled) throw const ShopLiveSyncException('Live sync stopped.');
    if (_busy) {
      _resyncRequested = true;
      return (pulled: 0, pushed: 0, skipped: true);
    }
    _busy = true;
    var totalPulled = 0;
    var totalPushed = 0;
    try {
      do {
        _resyncRequested = false;
        final pass = await _runSyncPass(
          db: db,
          shopId: shopId,
          localSnapshotBuilder: localSnapshotBuilder,
          applyRemoteUpdates: applyRemoteUpdates,
        );
        totalPulled += pass.pulled;
        totalPushed += pass.pushed;
      } while (_resyncRequested && !_cancelled);
      lastSyncedAt = DateTime.now();
      return (pulled: totalPulled, pushed: totalPushed, skipped: false);
    } finally {
      _busy = false;
    }
  }

  Future<({int pulled, int pushed})> _runSyncPass({
    required LocalDbService db,
    required String shopId,
    required Map<String, List<Map<String, dynamic>>> Function()
        localSnapshotBuilder,
    required Future<bool> Function(ShopSyncPullResult pull) applyRemoteUpdates,
  }) async {
    final cleanShopId = shopId.trim().isEmpty
        ? 'star_global_main'
        : shopId.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final meta = await _loadMeta(db, cleanShopId);

    // 1. Pull remote records changed since lastPulledServerMs.
    final pulledDocs = await _withAuthRetry(
      db,
      (token) => _fetchRemoteDocs(token, cleanShopId, meta.lastPulledServerMs),
    );
    if (_cancelled) throw const ShopLiveSyncException('Live sync stopped.');

    final localSnapshot = localSnapshotBuilder();
    final localKeys = <String>{};
    final localHashes = <String, String>{};
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    for (final entry in localSnapshot.entries) {
      final col = entry.key;
      for (final row in entry.value) {
        final id = (row['id'] ?? row['uid'])?.toString() ?? '';
        if (id.isEmpty) continue;
        final key = encodeDocKey(col, id);
        final payload = jsonEncode(row);
        final hash = hashPayload(payload, deleted: false);
        localKeys.add(key);
        localHashes[key] = hash;
        // Record when we first noticed an unpushed local change so older remote
        // records cannot overwrite or delete offline work.
        if (meta.pushedHashes[key] != hash) {
          meta.localDirtyAtMs.putIfAbsent(key, () => nowMs);
        } else {
          meta.localDirtyAtMs.remove(key);
        }
      }
    }

    final upserts = <String, Map<String, Map<String, dynamic>>>{};
    final deletes = <String, Set<String>>{};
    final pendingMetaForPulled = <String, ({String hash, int updatedAtMs, bool deleted})>{};
    var maxServerMs = meta.lastPulledServerMs;
    var appliedPullCount = 0;
    final ownUid = _auth.currentUid(db) ?? '';

    for (final record in pulledDocs) {
      if (record.serverUpdatedAtMs > maxServerMs) {
        maxServerMs = record.serverUpdatedAtMs;
      }
      final remoteHash = hashPayload(record.payload, deleted: record.deleted);
      if (record.updatedByDevice == ownUid &&
          meta.pushedHashes[record.key] == remoteHash) {
        continue;
      }
      if (localHashes[record.key] == remoteHash && !record.deleted) {
        meta.pushedHashes[record.key] = remoteHash;
        meta.recordUpdatedAtMs[record.key] = record.updatedAtMs;
        meta.localDirtyAtMs.remove(record.key);
        meta.tombstones.remove(record.key);
        continue;
      }

      final localDirtyTime = meta.localDirtyAtMs[record.key];
      final hasUnpushedLocalEdit =
          localHashes.containsKey(record.key) &&
          localHashes[record.key] != meta.pushedHashes[record.key];
      // On a brand-new PC (lastPulledServerMs == 0), never let factory defaults
      // clobber existing shop data pulled from the cloud.
      if (meta.lastPulledServerMs > 0 &&
          hasUnpushedLocalEdit &&
          localDirtyTime != null &&
          record.updatedAtMs < localDirtyTime) {
        continue;
      }
      final tombstoneUpdatedAt = meta.tombstones[record.key] ?? 0;
      if (!record.deleted && tombstoneUpdatedAt > record.updatedAtMs) {
        continue;
      }

      if (record.deleted) {
        if (localKeys.contains(record.key) ||
            meta.pushedHashes.containsKey(record.key)) {
          deletes
              .putIfAbsent(record.collection, () => <String>{})
              .add(record.recordId);
          appliedPullCount++;
        }
        pendingMetaForPulled[record.key] = (
          hash: remoteHash,
          updatedAtMs: record.updatedAtMs,
          deleted: true,
        );
      } else {
        if (record.payload.isEmpty) continue;
        try {
          final decoded = Map<String, dynamic>.from(
            jsonDecode(record.payload) as Map,
          );
          upserts.putIfAbsent(record.collection, () => {})[record.recordId] =
              decoded;
          pendingMetaForPulled[record.key] = (
            hash: remoteHash,
            updatedAtMs: record.updatedAtMs,
            deleted: false,
          );
          appliedPullCount++;
        } catch (_) {
          // Ignore malformed remote JSON rather than breaking sync loop.
        }
      }
    }

    var appliedOk = true;
    if (appliedPullCount > 0) {
      appliedOk = await applyRemoteUpdates(
        ShopSyncPullResult(
          upserts: upserts,
          deletes: deletes,
          appliedCount: appliedPullCount,
        ),
      );
      if (appliedOk) {
        for (final entry in pendingMetaForPulled.entries) {
          final key = entry.key;
          final info = entry.value;
          meta.pushedHashes[key] = info.hash;
          meta.recordUpdatedAtMs[key] = info.updatedAtMs;
          meta.localDirtyAtMs.remove(key);
          if (info.deleted) {
            meta.tombstones[key] = info.updatedAtMs;
          } else {
            meta.tombstones.remove(key);
          }
        }
      }
    }

    // 2. Push any local additions, edits, or deletions not yet in cloud.
    final postPullSnapshot = appliedPullCount > 0 && appliedOk
        ? localSnapshotBuilder()
        : localSnapshot;
    final postKeys = <String>{};
    final writes = <Map<String, dynamic>>[];
    final pendingMetaHashes = <String, String>{};
    final pendingMetaTimes = <String, int>{};
    final clearedTombstones = <String>{};
    final addedTombstones = <String, int>{};
    final pushNowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final root =
        'projects/$_projectId/databases/(default)/documents/shop_sync/$cleanShopId/records';

    for (final entry in postPullSnapshot.entries) {
      final col = entry.key;
      for (final row in entry.value) {
        final id = (row['id'] ?? row['uid'])?.toString() ?? '';
        if (id.isEmpty) continue;
        final key = encodeDocKey(col, id);
        postKeys.add(key);
        final payload = jsonEncode(row);
        if (utf8.encode(payload).length > 900000) continue;
        final hash = hashPayload(payload, deleted: false);
        if (meta.pushedHashes[key] == hash) continue;

        writes.add({
          'update': {
            'name': '$root/$key',
            'fields': {
              'collection': {'stringValue': col},
              'record_id': {'stringValue': id},
              'payload': {'stringValue': payload},
              'deleted': {'booleanValue': false},
              'updated_at_ms': {'integerValue': '$pushNowMs'},
              'updated_by_device': {'stringValue': ownUid},
            },
          },
          'updateTransforms': [
            {
              'fieldPath': 'server_updated_at',
              'setToServerValue': 'REQUEST_TIME',
            },
          ],
        });
        pendingMetaHashes[key] = hash;
        pendingMetaTimes[key] = pushNowMs;
        clearedTombstones.add(key);
      }
    }

    // Detect records that were previously synced and now deleted locally.
    for (final oldKey in meta.pushedHashes.keys.toList()) {
      if (postKeys.contains(oldKey)) continue;
      if (meta.tombstones.containsKey(oldKey)) continue;
      final sep = oldKey.indexOf('__');
      if (sep <= 0) continue;
      final col = oldKey.substring(0, sep);
      // Terminal heartbeats are per-device: never tombstone another PC's heartbeat.
      if (col == 'terminals') continue;
      final encodedId = oldKey.substring(sep + 2);
      String recordId;
      try {
        final padded = encodedId.padRight(
          encodedId.length + (4 - encodedId.length % 4) % 4,
          '=',
        );
        recordId = utf8.decode(base64Url.decode(padded));
      } catch (_) {
        continue;
      }
      final hash = hashPayload('', deleted: true);
      writes.add({
        'update': {
          'name': '$root/$oldKey',
          'fields': {
            'collection': {'stringValue': col},
            'record_id': {'stringValue': recordId},
            'payload': {'stringValue': ''},
            'deleted': {'booleanValue': true},
            'updated_at_ms': {'integerValue': '$pushNowMs'},
            'updated_by_device': {'stringValue': ownUid},
          },
        },
        'updateTransforms': [
          {
            'fieldPath': 'server_updated_at',
            'setToServerValue': 'REQUEST_TIME',
          },
        ],
      });
      pendingMetaHashes[oldKey] = hash;
      pendingMetaTimes[oldKey] = pushNowMs;
      addedTombstones[oldKey] = pushNowMs;
    }

    if (writes.isNotEmpty) {
      await _withAuthRetry(db, (token) async {
        final endpoint = Uri.parse(
          'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents:commit',
        );
        var batch = <Map<String, dynamic>>[];
        var size = 0;
        Future<void> flush() async {
          if (batch.isEmpty) return;
          await _transport('POST', endpoint, {'writes': batch}, token);
          batch = [];
          size = 0;
        }

        for (final w in writes) {
          final bytes = utf8.encode(jsonEncode(w)).length;
          if (batch.length >= 200 || size + bytes > 3800000) {
            await flush();
          }
          batch.add(w);
          size += bytes;
        }
        await flush();
      });
      meta.pushedHashes.addAll(pendingMetaHashes);
      meta.recordUpdatedAtMs.addAll(pendingMetaTimes);
      for (final key in clearedTombstones) {
        meta.tombstones.remove(key);
        meta.localDirtyAtMs.remove(key);
      }
      meta.tombstones.addAll(addedTombstones);
    }

    if (appliedOk) {
      meta.lastPulledServerMs = maxServerMs;
    }
    await _saveMeta(db, cleanShopId, meta);
    return (
      pulled: appliedOk ? appliedPullCount : 0,
      pushed: writes.length,
    );
  }

  Future<List<ShopSyncRecord>> _fetchRemoteDocs(
    String token,
    String shopId,
    int sinceServerMs,
  ) async {
    final records = <ShopSyncRecord>[];
    if (sinceServerMs <= 0) {
      String? pageToken;
      do {
        final query = {
          'pageSize': '300',
          if (pageToken != null && pageToken.isNotEmpty) 'pageToken': pageToken,
        };
        final uri = Uri.https(
          'firestore.googleapis.com',
          '/v1/projects/$_projectId/databases/(default)/documents/shop_sync/$shopId/records',
          query,
        );
        final raw = await _transport('GET', uri, null, token);
        if (raw is! Map) break;
        final docs = raw['documents'];
        if (docs is List) {
          for (final doc in docs) {
            if (doc is Map) {
              final parsed = ShopSyncRecord.fromFirestoreDocument(
                Map<String, dynamic>.from(doc),
              );
              if (parsed != null) records.add(parsed);
            }
          }
        }
        pageToken = raw['nextPageToken'] as String?;
      } while (pageToken != null && pageToken.isNotEmpty);
      return records;
    }

    // Incremental cursor strictly after last pulled server timestamp so idle polls
    // never re-read previously synced documents.
    var cutoffMs = sinceServerMs + 1;
    final seenKeys = <String, ShopSyncRecord>{};
    final endpoint = Uri.parse(
      'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/shop_sync/$shopId:runQuery',
    );
    while (true) {
      final cutoffIso = DateTime.fromMillisecondsSinceEpoch(
        cutoffMs,
        isUtc: true,
      ).toIso8601String();
      final raw = await _transport(
        'POST',
        endpoint,
        {
          'structuredQuery': {
            'from': [
              {'collectionId': 'records'},
            ],
            'where': {
              'fieldFilter': {
                'field': {'fieldPath': 'server_updated_at'},
                'op': 'GREATER_THAN_OR_EQUAL',
                'value': {'timestampValue': cutoffIso},
              },
            },
            'orderBy': [
              {
                'field': {'fieldPath': 'server_updated_at'},
                'direction': 'ASCENDING',
              },
            ],
            'limit': 500,
          },
        },
        token,
      );
      if (raw is! List) break;
      final page = <ShopSyncRecord>[];
      for (final item in raw) {
        if (item is Map && item['document'] is Map) {
          final parsed = ShopSyncRecord.fromFirestoreDocument(
            Map<String, dynamic>.from(item['document'] as Map),
          );
          if (parsed != null) {
            page.add(parsed);
            seenKeys[parsed.key] = parsed;
          }
        }
      }
      if (page.length < 500) break;
      final lastServerMs = page.last.serverUpdatedAtMs;
      if (lastServerMs <= cutoffMs) break;
      cutoffMs = lastServerMs;
    }
    records.addAll(seenKeys.values);
    return records;
  }
}

class _ShopSyncMeta {
  int lastPulledServerMs;
  final Map<String, String> pushedHashes;
  final Map<String, int> recordUpdatedAtMs;
  final Map<String, int> tombstones;
  final Map<String, int> localDirtyAtMs;

  _ShopSyncMeta({
    this.lastPulledServerMs = 0,
    Map<String, String>? pushedHashes,
    Map<String, int>? recordUpdatedAtMs,
    Map<String, int>? tombstones,
    Map<String, int>? localDirtyAtMs,
  }) : pushedHashes = pushedHashes ?? {},
       recordUpdatedAtMs = recordUpdatedAtMs ?? {},
       tombstones = tombstones ?? {},
       localDirtyAtMs = localDirtyAtMs ?? {};

  Map<String, dynamic> toMap() => {
    'lastPulledServerMs': lastPulledServerMs,
    'pushedHashes': pushedHashes,
    'recordUpdatedAtMs': recordUpdatedAtMs,
    'tombstones': tombstones,
    'localDirtyAtMs': localDirtyAtMs,
  };

  factory _ShopSyncMeta.fromMap(Map<String, dynamic> map) => _ShopSyncMeta(
    lastPulledServerMs: (map['lastPulledServerMs'] as num?)?.toInt() ?? 0,
    pushedHashes: map['pushedHashes'] is Map
        ? Map<String, String>.from(map['pushedHashes'] as Map)
        : {},
    recordUpdatedAtMs: map['recordUpdatedAtMs'] is Map
        ? (map['recordUpdatedAtMs'] as Map).map(
            (k, v) => MapEntry('$k', (v as num).toInt()),
          )
        : {},
    tombstones: map['tombstones'] is Map
        ? (map['tombstones'] as Map).map(
            (k, v) => MapEntry('$k', (v as num).toInt()),
          )
        : {},
    localDirtyAtMs: map['localDirtyAtMs'] is Map
        ? (map['localDirtyAtMs'] as Map).map(
            (k, v) => MapEntry('$k', (v as num).toInt()),
          )
        : {},
  );
}

Future<dynamic> _defaultHttpTransport(
  String method,
  Uri uri,
  Map<String, dynamic>? body,
  String? token,
) async {
  try {
    final isRefresh = uri.host == 'securetoken.googleapis.com';
    final headers = <String, String>{};
    if (method != 'GET') {
      headers['Content-Type'] = isRefresh
          ? 'application/x-www-form-urlencoded'
          : 'application/json; charset=utf-8';
    }
    if (token != null) {
      headers['Authorization'] = 'Bearer $token';
    }
    final payload = (body != null && method != 'GET')
        ? (isRefresh
              ? Uri(queryParameters: body.map((k, v) => MapEntry(k, '$v'))).query
              : jsonEncode(body))
        : null;
    final response = await sendPlatformHttpRequest(
      method: method,
      uri: uri,
      headers: headers,
      body: payload,
      connectTimeout: const Duration(seconds: 8),
      timeout: const Duration(seconds: 15),
    );
    final raw = response.body;
    final dynamic decoded;
    try {
      decoded = raw.isEmpty ? <String, dynamic>{} : jsonDecode(raw);
    } on FormatException {
      throw ShopLiveSyncException(
        'Unexpected non-JSON response (HTTP ${response.statusCode}).',
        offline: response.statusCode >= 500,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String? detail;
      if (decoded is Map && decoded['error'] is Map) {
        detail = (decoded['error'] as Map)['message']?.toString();
      }
      if (response.statusCode == 403) {
        throw const ShopLiveSyncException(
          'Cloud live sync access denied (check Firestore rules for shop_sync).',
        );
      }
      if (response.statusCode == 429) {
        throw const ShopLiveSyncException(
          'Cloud daily read/write quota exceeded (50k/day free limit). Resets daily at 1:30 PM SL time or enable Blaze in Firebase Console.',
          quotaExceeded: true,
        );
      }
      throw ShopLiveSyncException(
        'Cloud live sync HTTP ${response.statusCode}: ${detail ?? 'request rejected'}',
      );
    }
    return decoded;
  } on PlatformHttpNetworkException {
    throw const ShopLiveSyncException(
      'Internet unavailable. Saved locally; live sync will retry automatically.',
      offline: true,
    );
  } on TimeoutException {
    throw const ShopLiveSyncException(
      'Cloud live sync timed out. Saved locally; retrying.',
      offline: true,
    );
  }
}
