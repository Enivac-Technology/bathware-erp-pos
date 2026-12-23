import 'dart:async';
import 'dart:convert';

import 'web_platform_helper.dart';

import 'package:crypto/crypto.dart';

import '../firebase_options.dart';
import 'local_db_service.dart';

typedef CloudRequest = Future<Map<String, dynamic>> Function(
  Uri uri,
  Map<String, dynamic> body,
  String? token,
);
typedef DeviceSnapshot = Map<String, List<Map<String, dynamic>>>;

class DeviceSyncException implements Exception {
  const DeviceSyncException(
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

/// Replicates this installation's saved records without a staff cloud login.
/// The durable manifest is acknowledged only after every upload succeeds.
class DeviceSyncService {
  DeviceSyncService({CloudRequest? request})
    : _request = request ?? _httpRequest;
  final CloudRequest _request;
  Map<String, dynamic>? _identity;
  Map<String, String>? _manifest;
  String? _token;
  DateTime? _expiresAt;
  bool _busy = false;
  bool _cancelled = false;
  DateTime? lastSyncedAt;
  int lastWriteCount = 0;

  void dispose() {
    _cancelled = true;
  }

  Future<String> _authenticate(LocalDbService db) async {
    if (_token != null &&
        _expiresAt!.isAfter(DateTime.now().add(const Duration(minutes: 2)))) {
      return _token!;
    }
    final options = DefaultFirebaseOptions.currentPlatform;
    final stored = await db.readSetting('device_cloud_identity_v1');
    _identity ??= stored == null
        ? null
        : Map<String, dynamic>.from(jsonDecode(stored) as Map);
    final previous = _identity;
    final result = previous == null
        ? await _request(
            Uri.parse(
              'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${options.apiKey}',
            ),
            {'returnSecureToken': true},
            null,
          )
        : await _request(
            Uri.parse(
              'https://securetoken.googleapis.com/v1/token?key=${options.apiKey}',
            ),
            {
              'grant_type': 'refresh_token',
              'refresh_token': previous['refreshToken'],
            },
            null,
          );
    final uid = (result['localId'] ?? result['user_id']) as String?;
    final refresh =
        (result['refreshToken'] ?? result['refresh_token']) as String?;
    final token = (result['idToken'] ?? result['id_token']) as String?;
    if (uid == null ||
        refresh == null ||
        token == null ||
        (previous != null && previous['uid'] != uid)) {
      throw const DeviceSyncException(
        'Cloud device authentication returned an invalid identity.',
      );
    }
    // Persist before any business data upload. Never replace an established
    // identity on auth errors: that would orphan previously synced records.
    final identity = <String, dynamic>{'uid': uid, 'refreshToken': refresh};
    await db.writeSetting('device_cloud_identity_v1', jsonEncode(identity));
    _identity = identity;
    _token = token;
    _expiresAt = DateTime.now().add(
      Duration(
        seconds:
            int.tryParse('${result['expiresIn'] ?? result['expires_in']}') ??
            3600,
      ),
    );
    return token;
  }

  Future<int> upload(LocalDbService db, DeviceSnapshot snapshot) async {
    if (_busy) {
      throw const DeviceSyncException('Background sync is already running.');
    }
    if (_cancelled) throw const DeviceSyncException('Sync stopped.');
    _busy = true;
    try {
      final token = await _authenticate(db);
      final raw = await db.readSetting('device_cloud_manifest_v1');
      _manifest ??= raw == null
          ? {}
          : Map<String, String>.from(jsonDecode(raw) as Map);
      final journalRaw = await db.readSetting('device_cloud_inflight_v1');
      final knownKeys = <String>{
        ..._manifest!.keys,
        if (journalRaw != null)
          ...(jsonDecode(journalRaw) as List).cast<String>(),
      };
      final next = <String, String>{};
      final writes = <Map<String, dynamic>>[];
      final project = DefaultFirebaseOptions.currentPlatform.projectId;
      final root =
          'projects/$project/databases/(default)/documents/offline_devices/${_identity!['uid']}';
      for (final collection in snapshot.entries) {
        for (final row in collection.value) {
          final rawId = (row['id'] ?? row['uid']) as String?;
          if (rawId == null || rawId.isEmpty) {
            throw const DeviceSyncException('A saved record has no ID.');
          }
          final id = base64UrlEncode(utf8.encode(rawId)).replaceAll('=', '');
          final key = '${collection.key}/records/$id';
          final payload = jsonEncode(row);
          if (utf8.encode(payload).length > 900000) {
            throw const DeviceSyncException(
              'A record is too large for cloud sync. Local data is safe.',
            );
          }
          final hash = sha256.convert(utf8.encode(payload)).toString();
          next[key] = hash;
          if (_manifest![key] != hash) {
            writes.add({
              'update': {
                'name': '$root/tables/$key',
                'fields': {
                  'payload': {'stringValue': payload},
                  'updatedAt': {
                    'timestampValue': DateTime.now().toUtc().toIso8601String(),
                  },
                },
              },
            });
          }
        }
      }
      for (final key in knownKeys) {
        if (!next.containsKey(key)) writes.add({'delete': '$root/tables/$key'});
      }
      // Remember every key that might reach the server before sending anything.
      // If a later batch fails and a local record is deleted before retry, that
      // partially uploaded record must still be deleted remotely.
      await db.writeSetting(
        'device_cloud_inflight_v1',
        jsonEncode({...knownKeys, ...next.keys}.toList()),
      );
      // Commit batches stay well below Firestore's write and request-size limits.
      var batch = <Map<String, dynamic>>[];
      var size = 0;
      final endpoint = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$project/databases/(default)/documents:commit',
      );
      Future<void> commit() async {
        if (_cancelled) throw const DeviceSyncException('Sync stopped.');
        if (batch.isEmpty) return;
        await _request(endpoint, {'writes': batch}, token);
        batch = [];
        size = 0;
      }

      for (final write in writes) {
        final bytes = utf8.encode(jsonEncode(write)).length;
        if (batch.length >= 200 || size + bytes > 4000000) await commit();
        batch.add(write);
        size += bytes;
      }
      await commit();
      await db.writeSetting('device_cloud_manifest_v1', jsonEncode(next));
      _manifest = next;
      await db.writeSetting('device_cloud_inflight_v1', '[]');
      lastSyncedAt = DateTime.now();
      lastWriteCount = writes.length;
      await db.writeSetting(
        'device_cloud_last_synced_at',
        lastSyncedAt!.toIso8601String(),
      );
      return writes.length;
    } on DeviceSyncException catch (error) {
      if (error.message.contains('UNAUTHENTICATED') ||
          error.message.contains('401')) {
        _token = null;
      }
      rethrow;
    } finally {
      _busy = false;
    }
  }
}

Future<Map<String, dynamic>> _httpRequest(
  Uri uri,
  Map<String, dynamic> body,
  String? token,
) async {
  try {
    final isRefresh = uri.host == 'securetoken.googleapis.com';
    final headers = <String, String>{
      'Content-Type': isRefresh
          ? 'application/x-www-form-urlencoded'
          : 'application/json; charset=utf-8',
      if (token != null) 'Authorization': 'Bearer $token',
    };
    final payload = isRefresh
        ? Uri(queryParameters: body.map((k, v) => MapEntry(k, '$v'))).query
        : jsonEncode(body);
    final response = await sendPlatformHttpRequest(
      method: 'POST',
      uri: uri,
      headers: headers,
      body: payload,
      connectTimeout: const Duration(seconds: 8),
      timeout: const Duration(seconds: 15),
    );
    final raw = response.body;
    final data = raw.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(raw) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = data['error'] is Map
          ? (data['error'] as Map)['message']
          : null;
      if ('$detail'.contains('OPERATION_NOT_ALLOWED') ||
          '$detail'.contains('ADMIN_ONLY_OPERATION')) {
        throw const DeviceSyncException(
          'Cloud setup required: enable Anonymous sign-in in Firebase Authentication. Shop operations remain available offline.',
        );
      }
      if (response.statusCode == 403) {
        throw const DeviceSyncException(
          'Cloud setup required: allow this device in Firestore security rules. Shop operations remain available offline.',
        );
      }
      if (response.statusCode == 429) {
        throw const DeviceSyncException(
          'Cloud daily quota exceeded (429). Data is safely saved on this device.',
          quotaExceeded: true,
        );
      }
      throw DeviceSyncException(
        'Cloud sync HTTP ${response.statusCode}: ${detail ?? 'request rejected'}',
      );
    }
    return data;
  } on PlatformHttpNetworkException {
    throw const DeviceSyncException(
      'Internet unavailable. Saved locally; cloud sync will retry automatically.',
      offline: true,
    );
  } on TimeoutException {
    throw const DeviceSyncException(
      'Cloud connection timed out. Saved locally; sync will retry automatically.',
      offline: true,
    );
  }
}
