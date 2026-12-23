import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'firebase_auth_service.dart';
import 'local_db_service.dart';

/// Device-local accounts. Passwords are stored as salted PBKDF2-HMAC-SHA256
/// verifiers; neither passwords nor Firebase tokens are saved.
class LocalAuthService {
  LocalAuthService(this.db);
  final LocalDbService db;
  List<Map<String, dynamic>> _records = [];
  Future<void> _queue = Future.value();
  bool get needsSetup => _records.isEmpty;
  List<AppUserAccount> get accounts => _records.map(_account).toList();

  Future<T> _serialized<T>(Future<T> Function() action) {
    final next = _queue.then((_) => action());
    _queue = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  List<Map<String, dynamic>> exportRawRecords() =>
      _records.map((r) => Map<String, dynamic>.from(r)).toList();

  Future<bool> mergeSyncedRecords(
    List<Map<String, dynamic>> incoming, {
    Set<String> deletedUids = const {},
  }) => _serialized(() async {
    final byUid = <String, Map<String, dynamic>>{};
    for (final r in _records) {
      final uid = r['uid']?.toString() ?? '';
      if (uid.isEmpty || deletedUids.contains(uid)) continue;
      final email = (r['email']?.toString() ?? '').trim().toLowerCase();
      if (email.isEmpty) continue;
      byUid[uid] = Map<String, dynamic>.from(r);
    }

    var changed = byUid.length != _records.length;
    for (final raw in incoming) {
      final uid = raw['uid']?.toString() ?? '';
      final email = (raw['email']?.toString() ?? '').trim().toLowerCase();
      final salt = raw['salt']?.toString() ?? '';
      final verifier = raw['verifier']?.toString() ?? '';
      if (uid.isEmpty ||
          email.isEmpty ||
          salt.isEmpty ||
          verifier.isEmpty ||
          deletedUids.contains(uid)) {
        continue;
      }
      final pinSalt = raw['pinSalt']?.toString() ?? '';
      final pinVerifier = raw['pinVerifier']?.toString() ?? '';
      final recSalt = raw['recoverySalt']?.toString() ?? '';
      final recVerifier = raw['recoveryVerifier']?.toString() ?? '';
      final normalized = <String, dynamic>{
        'uid': uid,
        'email': email,
        'name': (raw['name']?.toString() ?? '').trim().isEmpty
            ? email.split('@').first
            : raw['name'].toString().trim(),
        'role': raw['role']?.toString() == 'admin' ? 'admin' : 'cashier',
        'active': raw['active'] is bool ? raw['active'] as bool : true,
        'createdAt':
            raw['createdAt']?.toString() ?? DateTime.now().toUtc().toIso8601String(),
        'updatedAtMs': (raw['updatedAtMs'] as num?)?.toInt() ?? 0,
        'salt': salt,
        'verifier': verifier,
        if (pinSalt.isNotEmpty && pinVerifier.isNotEmpty) ...{
          'pinSalt': pinSalt,
          'pinVerifier': pinVerifier,
        },
        if (recSalt.isNotEmpty && recVerifier.isNotEmpty) ...{
          'recoverySalt': recSalt,
          'recoveryVerifier': recVerifier,
        },
      };
      final existing = byUid[uid];
      if (existing == null) {
        byUid[uid] = normalized;
        changed = true;
      } else {
        final existingUpdated =
            (existing['updatedAtMs'] as num?)?.toInt() ?? 0;
        final incomingUpdated =
            (normalized['updatedAtMs'] as num?)?.toInt() ?? 0;
        final wins = incomingUpdated > existingUpdated;
        if (wins && jsonEncode(existing) != jsonEncode(normalized)) {
          byUid[uid] = normalized;
          changed = true;
        }
      }
    }

    // Deduplicate any conflicting emails keeping the newest updated record.
    final byEmail = <String, Map<String, dynamic>>{};
    for (final row in byUid.values) {
      final email = (row['email']?.toString() ?? '').trim().toLowerCase();
      final prev = byEmail[email];
      if (prev == null) {
        byEmail[email] = row;
        continue;
      }
      final prevUpdated = (prev['updatedAtMs'] as num?)?.toInt() ?? 0;
      final curUpdated = (row['updatedAtMs'] as num?)?.toInt() ?? 0;
      final prevUid = prev['uid']?.toString() ?? '';
      final curUid = row['uid']?.toString() ?? '';
      if (curUpdated > prevUpdated ||
          (curUpdated == prevUpdated && curUid.compareTo(prevUid) > 0)) {
        byEmail[email] = row;
      }
      changed = true;
    }

    if (!changed) return false;
    final next = byEmail.values.toList()
      ..sort(
        (a, b) => (a['createdAt']?.toString() ?? '').compareTo(
          b['createdAt']?.toString() ?? '',
        ),
      );
    await db.writeSetting('local_accounts_v1', jsonEncode(next));
    _records = next;
    return true;
  });

  Future<void> init() async {
    final raw = await db.readSetting('local_accounts_v1');
    if (raw != null) {
      _records = (jsonDecode(raw) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
  }

  AppUserAccount _account(Map<String, dynamic> row) => AppUserAccount(
    uid: row['uid'] as String,
    email: row['email'] as String,
    displayName: row['name'] as String,
    role: row['role'] as String,
    active: row['active'] as bool,
    createdAt: row['createdAt'] as String,
    hasPin: (row['pinVerifier']?.toString() ?? '').isNotEmpty,
  );

  String _generateSalt() =>
      base64Encode(List.generate(32, (_) => Random.secure().nextInt(256)));

  bool _constantTimeEqual(String b64A, String b64B) {
    final a = base64Decode(b64A);
    final b = base64Decode(b64B);
    var diff = a.length ^ b.length;
    for (var i = 0; i < a.length && i < b.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  Future<void> _validateUniquePin(String pin, {String? excludeUid}) async {
    if (!RegExp(r'^\d{4,8}$').hasMatch(pin)) {
      throw ArgumentError('Use a 4 to 8 digit numeric PIN.');
    }
    for (final r in _records) {
      if (excludeUid != null && r['uid'] == excludeUid) continue;
      final pinSalt = r['pinSalt']?.toString() ?? '';
      final pinVerifier = r['pinVerifier']?.toString() ?? '';
      if (pinSalt.isEmpty || pinVerifier.isEmpty) continue;
      final derived = await compute(_derive, [pin, pinSalt]);
      if (_constantTimeEqual(derived, pinVerifier)) {
        throw ArgumentError(
          'This PIN is already used by "${r['name'] ?? r['email']}". Choose a unique PIN per staff member.',
        );
      }
    }
  }

  Future<AppUserAccount> create({
    required String name,
    required String email,
    required String password,
    required bool admin,
    String? pin,
  }) => _serialized(() async {
    if (admin && !needsSetup) throw StateError('Administrator already exists.');
    final normalized = email.trim().toLowerCase();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(normalized)) {
      throw ArgumentError('Enter a valid email address.');
    }
    if (password.length < 6) {
      throw ArgumentError('Use at least 6 password characters.');
    }
    if (_records.any((r) => r['email'] == normalized)) {
      throw ArgumentError('An account already uses this email.');
    }
    final cleanPin = (pin ?? '').trim();
    String? pinSalt;
    String? pinVerifier;
    if (cleanPin.isNotEmpty) {
      await _validateUniquePin(cleanPin);
      pinSalt = _generateSalt();
      pinVerifier = await compute(_derive, [cleanPin, pinSalt]);
    }
    final salt = _generateSalt();
    final verifier = await compute(_derive, [password, salt]);
    final now = DateTime.now().toUtc();
    final row = <String, dynamic>{
      'uid': 'local-$salt',
      'email': normalized,
      'name': name.trim().isEmpty ? normalized.split('@').first : name.trim(),
      'role': admin ? 'admin' : 'cashier',
      'active': true,
      'createdAt': now.toIso8601String(),
      'updatedAtMs': now.millisecondsSinceEpoch,
      'salt': salt,
      'verifier': verifier,
      if (pinSalt != null && pinVerifier != null) ...{
        'pinSalt': pinSalt,
        'pinVerifier': pinVerifier,
      },
    };
    final next = [..._records, row];
    await db.writeSetting('local_accounts_v1', jsonEncode(next));
    _records = next;
    return _account(row);
  });

  Future<AppUserAccount> updateAccount({
    required String uid,
    String? name,
    String? email,
    String? newPassword,
    String? newPin,
    bool clearPin = false,
  }) => _serialized(() async {
    final idx = _records.indexWhere((r) => r['uid'] == uid);
    if (idx == -1) throw StateError('Account not found.');
    final current = Map<String, dynamic>.from(_records[idx]);

    if (name != null && name.trim().length < 2) {
      throw ArgumentError('Name must be at least 2 characters.');
    }
    final nextEmail = email == null
        ? current['email'] as String
        : email.trim().toLowerCase();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(nextEmail)) {
      throw ArgumentError('Enter a valid email address.');
    }
    if (_records.any((r) => r['uid'] != uid && r['email'] == nextEmail)) {
      throw ArgumentError('An account already uses this email.');
    }

    if (newPassword != null && newPassword.isNotEmpty) {
      if (newPassword.length < 6) {
        throw ArgumentError('Use at least 6 password characters.');
      }
      final salt = _generateSalt();
      current['salt'] = salt;
      current['verifier'] = await compute(_derive, [newPassword, salt]);
    }

    if (clearPin) {
      current.remove('pinSalt');
      current.remove('pinVerifier');
    } else if (newPin != null && newPin.trim().isNotEmpty) {
      final cleanPin = newPin.trim();
      await _validateUniquePin(cleanPin, excludeUid: uid);
      final pinSalt = _generateSalt();
      current['pinSalt'] = pinSalt;
      current['pinVerifier'] = await compute(_derive, [cleanPin, pinSalt]);
    }

    if (name != null) {
      current['name'] = name.trim();
    }
    current['email'] = nextEmail;
    current['updatedAtMs'] = DateTime.now().toUtc().millisecondsSinceEpoch;

    final next = [..._records];
    next[idx] = current;
    await db.writeSetting('local_accounts_v1', jsonEncode(next));
    _records = next;
    return _account(current);
  });

  Future<AppUserAccount?> signIn(String email, String password) async {
    final row = _records
        .where((r) => r['email'] == email.trim().toLowerCase())
        .firstOrNull;
    if (row == null || row['active'] != true) return null;
    final actual = await compute(_derive, [password, row['salt'] as String]);
    return _constantTimeEqual(actual, row['verifier'] as String)
        ? _account(row)
        : null;
  }

  Future<AppUserAccount?> signInWithPin(String pin) async {
    final clean = pin.trim();
    if (!RegExp(r'^\d{4,8}$').hasMatch(clean)) return null;
    for (final row in _records) {
      if (row['active'] != true) continue;
      final pinSalt = row['pinSalt']?.toString() ?? '';
      final pinVerifier = row['pinVerifier']?.toString() ?? '';
      if (pinSalt.isEmpty || pinVerifier.isEmpty) continue;
      final actual = await compute(_derive, [clean, pinSalt]);
      if (_constantTimeEqual(actual, pinVerifier)) {
        return _account(row);
      }
    }
    return null;
  }

  bool hasRecoveryKey(String uid) {
    final row = _records.where((r) => r['uid'] == uid).firstOrNull;
    if (row == null) return false;
    return (row['recoveryVerifier']?.toString() ?? '').isNotEmpty;
  }

  Future<bool> verifyPassword(String uid, String password) async {
    final row = _records.where((r) => r['uid'] == uid).firstOrNull;
    if (row == null) return false;
    final actual = await compute(_derive, [password, row['salt'] as String]);
    return _constantTimeEqual(actual, row['verifier'] as String);
  }

  Future<String> generateAdminRecoveryKey(String uid) => _serialized(() async {
    final idx = _records.indexWhere((r) => r['uid'] == uid);
    if (idx < 0 || _records[idx]['role'] != 'admin') {
      throw StateError('Only an active Super Admin can generate a recovery key.');
    }
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = Random.secure();
    final rawChars = List.generate(
      16,
      (_) => alphabet[rng.nextInt(alphabet.length)],
    ).join();
    final formatted =
        '${rawChars.substring(0, 4)}-${rawChars.substring(4, 8)}-'
        '${rawChars.substring(8, 12)}-${rawChars.substring(12, 16)}';
    final recSalt = _generateSalt();
    final recVerifier = await compute(_derive, [rawChars, recSalt]);
    final next = _records.map((r) => Map<String, dynamic>.from(r)).toList();
    next[idx]['recoverySalt'] = recSalt;
    next[idx]['recoveryVerifier'] = recVerifier;
    next[idx]['updatedAtMs'] = DateTime.now().toUtc().millisecondsSinceEpoch;
    await db.writeSetting('local_accounts_v1', jsonEncode(next));
    _records = next;
    return formatted;
  });

  Future<String?> resetPasswordWithRecoveryKey({
    required String email,
    required String recoveryKey,
    required String newPassword,
    String? newPin,
  }) => _serialized(() async {
    if (newPassword.length < 6) {
      return 'New password must be at least 6 characters.';
    }
    final normalizedEmail = email.trim().toLowerCase();
    final normalizedKey = recoveryKey
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (normalizedKey.length < 12) {
      return 'Enter your full 16-character Recovery Key.';
    }
    final idx = _records.indexWhere(
      (r) => r['email'] == normalizedEmail && r['role'] == 'admin',
    );
    if (idx < 0) {
      return 'No Super Admin account found with email "$normalizedEmail".';
    }
    final recSalt = _records[idx]['recoverySalt']?.toString() ?? '';
    final recVerifier = _records[idx]['recoveryVerifier']?.toString() ?? '';
    if (recSalt.isEmpty || recVerifier.isEmpty) {
      return 'No Recovery Key has been generated yet. Use Admin PIN reset instead.';
    }
    final actual = await compute(_derive, [normalizedKey, recSalt]);
    if (!_constantTimeEqual(actual, recVerifier)) {
      return 'Invalid Recovery Key.';
    }
    final next = _records.map((r) => Map<String, dynamic>.from(r)).toList();
    final salt = _generateSalt();
    next[idx]['salt'] = salt;
    next[idx]['verifier'] = await compute(_derive, [newPassword, salt]);
    if (newPin != null && newPin.trim().isNotEmpty) {
      final cleanPin = newPin.trim();
      if (!RegExp(r'^\d{4,8}$').hasMatch(cleanPin)) {
        return 'PIN must be 4 to 8 digits.';
      }
      await _validateUniquePin(cleanPin, excludeUid: next[idx]['uid'] as String);
      final pinSalt = _generateSalt();
      next[idx]['pinSalt'] = pinSalt;
      next[idx]['pinVerifier'] = await compute(_derive, [cleanPin, pinSalt]);
    }
    next[idx]['updatedAtMs'] = DateTime.now().toUtc().millisecondsSinceEpoch;
    await db.writeSetting('local_accounts_v1', jsonEncode(next));
    _records = next;
    return null;
  });

  Future<String?> resetPasswordWithAdminPin({
    required String adminPin,
    required String targetEmail,
    required String newPassword,
  }) => _serialized(() async {
    if (newPassword.length < 6) {
      return 'New password must be at least 6 characters.';
    }
    final cleanPin = adminPin.trim();
    if (!RegExp(r'^\d{4,8}$').hasMatch(cleanPin)) {
      return 'Enter your 4 to 8 digit Super Admin PIN.';
    }
    var verifiedAdmin = false;
    for (final row in _records) {
      if (row['active'] != true || row['role'] != 'admin') continue;
      final pinSalt = row['pinSalt']?.toString() ?? '';
      final pinVerifier = row['pinVerifier']?.toString() ?? '';
      if (pinSalt.isEmpty || pinVerifier.isEmpty) continue;
      final actual = await compute(_derive, [cleanPin, pinSalt]);
      if (_constantTimeEqual(actual, pinVerifier)) {
        verifiedAdmin = true;
        break;
      }
    }
    if (!verifiedAdmin) {
      return 'Invalid Super Admin PIN.';
    }
    final normalizedEmail = targetEmail.trim().toLowerCase();
    final idx = _records.indexWhere((r) => r['email'] == normalizedEmail);
    if (idx < 0) {
      return 'No account found with email "$normalizedEmail".';
    }
    final next = _records.map((r) => Map<String, dynamic>.from(r)).toList();
    final salt = _generateSalt();
    next[idx]['salt'] = salt;
    next[idx]['verifier'] = await compute(_derive, [newPassword, salt]);
    next[idx]['updatedAtMs'] = DateTime.now().toUtc().millisecondsSinceEpoch;
    await db.writeSetting('local_accounts_v1', jsonEncode(next));
    _records = next;
    return null;
  });

  Future<void> setActive(String uid, bool active) => _serialized(() async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final next = _records
        .map(
          (r) => <String, dynamic>{
            ...r,
            if (r['uid'] == uid) ...{'active': active, 'updatedAtMs': nowMs},
          },
        )
        .toList();
    await db.writeSetting('local_accounts_v1', jsonEncode(next));
    _records = next;
  });
}

// PBKDF2 block 1 produces the full 256-bit verifier.
String _derive(List<String> input) {
  final hmac = Hmac(sha256, utf8.encode(input[0]));
  var block = hmac.convert([...base64Decode(input[1]), 0, 0, 0, 1]).bytes;
  final result = List<int>.from(block);
  for (var iteration = 1; iteration < 100000; iteration++) {
    block = hmac.convert(block).bytes;
    for (var i = 0; i < result.length; i++) {
      result[i] ^= block[i];
    }
  }
  return base64Encode(result);
}
