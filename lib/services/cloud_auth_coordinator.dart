import 'dart:async';
import 'dart:convert';

import '../firebase_options.dart';
import 'local_db_service.dart';

typedef AuthTransport = Future<dynamic> Function(
  String method,
  Uri uri,
  Map<String, dynamic>? body,
  String? token,
);

/// Coordinates Firebase anonymous device authentication across services so
/// concurrent startup calls never race on `accounts:signUp` or overwrite
/// `device_cloud_identity_v1`.
class CloudAuthCoordinator {
  static const identitySettingKey = 'device_cloud_identity_v1';

  final Map<LocalDbService, _CachedAuthState> _states = {};
  final Map<LocalDbService, Future<String>> _inFlight = {};

  Future<String> getIdToken(
    LocalDbService db,
    AuthTransport transport, {
    bool forceRefresh = false,
  }) {
    final cached = _states[db];
    if (!forceRefresh &&
        cached != null &&
        cached.token != null &&
        cached.expiresAt != null &&
        cached.expiresAt!.isAfter(
          DateTime.now().add(const Duration(minutes: 2)),
        )) {
      return Future.value(cached.token!);
    }

    final existing = _inFlight[db];
    if (existing != null) return existing;

    late final Future<String> future;
    future = (() async {
      try {
        return await _authenticate(db, transport, forceRefresh: forceRefresh);
      } finally {
        if (identical(_inFlight[db], future)) {
          _inFlight.remove(db);
        }
      }
    })();
    _inFlight[db] = future;
    return future;
  }

  String? currentUid(LocalDbService db) => _states[db]?.identity?['uid'] as String?;

  void invalidateToken(LocalDbService db) {
    final state = _states[db];
    if (state != null) {
      state.token = null;
      state.expiresAt = null;
    }
  }

  Future<String> _authenticate(
    LocalDbService db,
    AuthTransport transport, {
    required bool forceRefresh,
  }) async {
    final state = _states.putIfAbsent(db, _CachedAuthState.new);
    if (!forceRefresh &&
        state.token != null &&
        state.expiresAt != null &&
        state.expiresAt!.isAfter(
          DateTime.now().add(const Duration(minutes: 2)),
        )) {
      return state.token!;
    }

    final apiKey = DefaultFirebaseOptions.currentPlatform.apiKey;
    final stored = await db.readSetting(identitySettingKey);
    if (state.identity == null && stored != null && stored.isNotEmpty) {
      try {
        state.identity = Map<String, dynamic>.from(jsonDecode(stored) as Map);
      } catch (_) {
        state.identity = null;
      }
    }

    final previous = state.identity;
    final dynamic rawResult = previous == null
        ? await transport(
            'POST',
            Uri.parse(
              'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=$apiKey',
            ),
            {'returnSecureToken': true},
            null,
          )
        : await transport(
            'POST',
            Uri.parse(
              'https://securetoken.googleapis.com/v1/token?key=$apiKey',
            ),
            {
              'grant_type': 'refresh_token',
              'refresh_token': previous['refreshToken'],
            },
            null,
          );
    final result = rawResult is Map<String, dynamic>
        ? rawResult
        : Map<String, dynamic>.from(rawResult as Map);
    final uid = (result['localId'] ?? result['user_id']) as String?;
    final refresh =
        (result['refreshToken'] ?? result['refresh_token']) as String?;
    final token = (result['idToken'] ?? result['id_token']) as String?;
    if (uid == null ||
        refresh == null ||
        token == null ||
        (previous != null && previous['uid'] != uid)) {
      throw StateError(
        'Cloud authentication returned an invalid device identity.',
      );
    }

    final identity = <String, dynamic>{'uid': uid, 'refreshToken': refresh};
    await db.writeSetting(identitySettingKey, jsonEncode(identity));
    state.identity = identity;
    state.token = token;
    state.expiresAt = DateTime.now().add(
      Duration(
        seconds:
            int.tryParse('${result['expiresIn'] ?? result['expires_in']}') ??
            3600,
      ),
    );
    return token;
  }
}

class _CachedAuthState {
  Map<String, dynamic>? identity;
  String? token;
  DateTime? expiresAt;
}

final sharedCloudAuth = CloudAuthCoordinator();
