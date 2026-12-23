import 'dart:async';
import 'dart:convert';

import '../firebase_options.dart';
import 'web_platform_helper.dart';

class FirebaseAuthSession {
  final String uid;
  final String email;
  final String? displayName;
  final String idToken;
  final String refreshToken;
  final DateTime expiresAt;

  const FirebaseAuthSession({
    required this.uid,
    required this.email,
    this.displayName,
    required this.idToken,
    required this.refreshToken,
    required this.expiresAt,
  });
}

class AppUserAccount {
  final String uid;
  final String email;
  final String displayName;
  final String role; // 'admin' or 'cashier'
  final bool active;
  final String? createdAt;
  final bool hasPin;

  const AppUserAccount({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.role,
    required this.active,
    this.createdAt,
    this.hasPin = false,
  });

  bool get isAdmin => role == 'admin';
}

class FirebaseAuthException implements Exception {
  final String code;
  final String message;

  const FirebaseAuthException({required this.code, required this.message});

  @override
  String toString() => message;
}

/// Authenticates users against Firebase Authentication (Identity Toolkit REST API)
/// and manages strict role records in Cloud Firestore (`users/{uid}`).
class FirebaseAuthService {
  static const _authBaseUrl = 'https://identitytoolkit.googleapis.com/v1';

  String get _apiKey => DefaultFirebaseOptions.currentPlatform.apiKey;
  String get _projectId => DefaultFirebaseOptions.currentPlatform.projectId;
  String get _firestoreUsersUrl =>
      'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/users';

  Future<FirebaseAuthSession> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    final uri = Uri.parse(
      '$_authBaseUrl/accounts:signInWithPassword?key=$_apiKey',
    );

    final data =
        await _requestJson(
          method: 'POST',
          uri: uri,
          body: {
            'email': email.trim(),
            'password': password,
            'returnSecureToken': true,
          },
        ) ??
        const <String, dynamic>{};

    final expiresInSec =
        int.tryParse(data['expiresIn']?.toString() ?? '3600') ?? 3600;

    return FirebaseAuthSession(
      uid: data['localId']?.toString() ?? '',
      email: data['email']?.toString() ?? email.trim(),
      displayName: data['displayName']?.toString(),
      idToken: data['idToken']?.toString() ?? '',
      refreshToken: data['refreshToken']?.toString() ?? '',
      expiresAt: DateTime.now().add(Duration(seconds: expiresInSec)),
    );
  }

  Future<void> sendPasswordResetEmail(String email) async {
    final uri = Uri.parse('$_authBaseUrl/accounts:sendOobCode?key=$_apiKey');

    await _requestJson(
      method: 'POST',
      uri: uri,
      body: {
        'requestType': 'PASSWORD_RESET',
        'email': email.trim(),
      },
    );
  }

  Future<AppUserAccount?> getUserRoleDocument({
    required String uid,
    required String idToken,
  }) async {
    final uri = Uri.parse('$_firestoreUsersUrl/$uid');
    final data = await _requestJson(
      method: 'GET',
      uri: uri,
      bearerToken: idToken,
      allowNotFound: true,
    );
    if (data == null) return null;
    return _parseFirestoreUserDoc(data, fallbackUid: uid);
  }

  Future<bool> hasAnyUserDocuments({required String idToken}) async {
    final uri = Uri.parse('$_firestoreUsersUrl?pageSize=1');
    final data = await _requestJson(
      method: 'GET',
      uri: uri,
      bearerToken: idToken,
      allowNotFound: true,
    );
    final docs = data?['documents'] as List<dynamic>?;
    return docs != null && docs.isNotEmpty;
  }

  Future<AppUserAccount> saveUserRoleDocument({
    required String uid,
    required String email,
    required String displayName,
    required String role,
    required String idToken,
    String? createdBy,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final fields = <String, dynamic>{
      'uid': {'stringValue': uid},
      'email': {'stringValue': email.trim()},
      'displayName': {'stringValue': displayName.trim()},
      'role': {'stringValue': role},
      'active': {'booleanValue': true},
      'createdAt': {'stringValue': nowIso},
      if (createdBy != null && createdBy.isNotEmpty)
        'createdBy': {'stringValue': createdBy},
    };

    final uri = Uri.parse('$_firestoreUsersUrl/$uid');
    await _requestJson(
      method: 'PATCH',
      uri: uri,
      bearerToken: idToken,
      body: {'fields': fields},
    );

    return AppUserAccount(
      uid: uid,
      email: email.trim(),
      displayName: displayName.trim(),
      role: role,
      active: true,
      createdAt: nowIso,
    );
  }

  Future<AppUserAccount> createCashierAccount({
    required String name,
    required String email,
    required String password,
    required String adminIdToken,
    required String adminEmail,
  }) async {
    // 1. Create Firebase Auth user via Identity Toolkit signUp
    final signUpUri = Uri.parse('$_authBaseUrl/accounts:signUp?key=$_apiKey');
    final signUpData =
        await _requestJson(
          method: 'POST',
          uri: signUpUri,
          body: {
            'email': email.trim(),
            'password': password,
            'returnSecureToken': true,
          },
        ) ??
        const <String, dynamic>{};

    final newUid = signUpData['localId']?.toString() ?? '';
    final newIdToken = signUpData['idToken']?.toString() ?? '';
    if (newUid.isEmpty) {
      throw const FirebaseAuthException(
        code: 'CREATE_FAILED',
        message: 'Failed to create cashier account in Firebase Auth.',
      );
    }

    // 2. Set displayName on Firebase Auth profile (best effort)
    if (newIdToken.isNotEmpty && name.trim().isNotEmpty) {
      try {
        final updateUri = Uri.parse(
          '$_authBaseUrl/accounts:update?key=$_apiKey',
        );
        await _requestJson(
          method: 'POST',
          uri: updateUri,
          body: {
            'idToken': newIdToken,
            'displayName': name.trim(),
            'returnSecureToken': false,
          },
        );
      } catch (_) {
        // Non-fatal if profile update fails; Firestore doc holds displayName.
      }
    }

    // 3. Write strict cashier role document in Firestore `users/{uid}`
    try {
      return await saveUserRoleDocument(
        uid: newUid,
        email: email,
        displayName: name,
        role: 'cashier',
        idToken: adminIdToken,
        createdBy: adminEmail,
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'PERMISSION_DENIED' && newIdToken.isNotEmpty) {
        return await saveUserRoleDocument(
          uid: newUid,
          email: email,
          displayName: name,
          role: 'cashier',
          idToken: newIdToken,
          createdBy: adminEmail,
        );
      }
      rethrow;
    }
  }

  Future<List<AppUserAccount>> listUserAccounts({
    required String idToken,
  }) async {
    final uri = Uri.parse('$_firestoreUsersUrl?pageSize=100');
    final data = await _requestJson(
      method: 'GET',
      uri: uri,
      bearerToken: idToken,
      allowNotFound: true,
    );
    final docs = data?['documents'] as List<dynamic>? ?? const [];
    final accounts = docs
        .whereType<Map<String, dynamic>>()
        .map((doc) => _parseFirestoreUserDoc(doc))
        .toList();

    accounts.sort((a, b) {
      if (a.isAdmin != b.isAdmin) return a.isAdmin ? -1 : 1;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return accounts;
  }

  Future<void> setUserActive({
    required String uid,
    required bool active,
    required String idToken,
  }) async {
    final uri = Uri.parse(
      '$_firestoreUsersUrl/$uid?updateMask.fieldPaths=active',
    );
    await _requestJson(
      method: 'PATCH',
      uri: uri,
      bearerToken: idToken,
      body: {
        'fields': {
          'active': {'booleanValue': active},
        },
      },
    );
  }

  AppUserAccount _parseFirestoreUserDoc(
    Map<String, dynamic> doc, {
    String? fallbackUid,
  }) {
    final namePath = doc['name']?.toString() ?? '';
    final docId = namePath.isNotEmpty
        ? namePath.split('/').last
        : (fallbackUid ?? '');
    final fields = doc['fields'] as Map<String, dynamic>? ?? const {};

    String str(String key) =>
        (fields[key] as Map<String, dynamic>?)?['stringValue']?.toString() ??
        '';
    bool flag(String key, {bool defaultValue = true}) =>
        (fields[key] as Map<String, dynamic>?)?['booleanValue'] as bool? ??
        defaultValue;

    final email = str('email');
    final displayName = str('displayName');
    final role = str('role').toLowerCase();

    return AppUserAccount(
      uid: str('uid').isNotEmpty ? str('uid') : docId,
      email: email,
      displayName: displayName.isNotEmpty ? displayName : email,
      role: role == 'admin' ? 'admin' : 'cashier',
      active: flag('active'),
      createdAt: str('createdAt').isNotEmpty ? str('createdAt') : null,
    );
  }

  Future<Map<String, dynamic>?> _requestJson({
    required String method,
    required Uri uri,
    Map<String, dynamic>? body,
    String? bearerToken,
    bool allowNotFound = false,
  }) async {
    try {
      final headers = <String, String>{
        'Content-Type': 'application/json; charset=utf-8',
        if (bearerToken != null && bearerToken.isNotEmpty)
          'Authorization': 'Bearer $bearerToken',
      };
      final response = await sendPlatformHttpRequest(
        method: method,
        uri: uri,
        headers: headers,
        body: body != null ? jsonEncode(body) : null,
        connectTimeout: const Duration(seconds: 12),
        timeout: const Duration(seconds: 15),
      );
      final raw = response.body;

      if (allowNotFound && response.statusCode == 404) {
        return null;
      }

      final decoded = raw.isNotEmpty
          ? jsonDecode(raw) as Map<String, dynamic>
          : <String, dynamic>{};

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return decoded;
      }

      final errorObj = decoded['error'] as Map<String, dynamic>?;
      final statusStr = errorObj?['status']?.toString();
      final rawMsg = errorObj?['message']?.toString() ?? 'AUTH_ERROR';
      final code = (statusStr == 'PERMISSION_DENIED')
          ? 'PERMISSION_DENIED'
          : rawMsg.split(':').first.trim();

      throw FirebaseAuthException(
        code: code,
        message: _friendlyErrorMessage(code, rawMsg),
      );
    } on FirebaseAuthException {
      rethrow;
    } on PlatformHttpNetworkException {
      throw const FirebaseAuthException(
        code: 'NETWORK_ERROR',
        message:
            'Unable to reach Firebase. Please check your internet connection.',
      );
    } on TimeoutException {
      throw const FirebaseAuthException(
        code: 'TIMEOUT',
        message: 'Firebase request timed out. Please try again.',
      );
    } catch (e) {
      throw FirebaseAuthException(
        code: 'UNKNOWN',
        message: 'Firebase request failed: $e',
      );
    }
  }

  String _friendlyErrorMessage(String code, String rawMsg) {
    switch (code) {
      case 'INVALID_LOGIN_CREDENTIALS':
      case 'INVALID_PASSWORD':
      case 'EMAIL_NOT_FOUND':
        return 'Invalid email or password. Please check your credentials.';
      case 'INVALID_EMAIL':
        return 'Please enter a valid email address.';
      case 'EMAIL_EXISTS':
        return 'An account with this email already exists.';
      case 'WEAK_PASSWORD':
        return 'Password is too weak. Use at least 6 characters.';
      case 'USER_DISABLED':
        return 'This account has been disabled by an administrator.';
      case 'TOO_MANY_ATTEMPTS_TRY_LATER':
        return 'Too many failed attempts. Please wait a few minutes and try again.';
      case 'OPERATION_NOT_ALLOWED':
        return 'Email/Password sign-in is not enabled in Firebase Console.';
      case 'PERMISSION_DENIED':
        return 'Cloud Firestore permission denied for the "users" collection. Please check your Firestore rules.';
      default:
        return 'Firebase error ($code): $rawMsg';
    }
  }
}
