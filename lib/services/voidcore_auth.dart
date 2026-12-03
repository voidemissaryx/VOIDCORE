import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'auth_validators.dart';

class VoidcoreAuthService {
  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static const _access = 'voidcore.auth.access';
  static const _refresh = 'voidcore.auth.refresh';
  static const _cachedUser = 'voidcore.auth.cached_user';
  static const _storage = FlutterSecureStorage();
  static const redirectUrl = 'voidcore://auth-callback';
  static bool get isConfigured => _url.startsWith('https://') && _key.isNotEmpty;
  String get _base => _url.replaceAll(RegExp(r'/+$'), '');

  Future<Map<String, dynamic>?> currentUser() async {
    if (!isConfigured) return null;
    var token = await _getAccessToken();
    if (token == null) return null;

    try {
      var r = await http.get(
        Uri.parse('$_base/auth/v1/user'),
        headers: {'apikey': _key, 'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 7));
      if (r.statusCode == 401) {
        token = await _getAccessToken(forceRefresh: true);
        if (token == null) return null;
        r = await http.get(
          Uri.parse('$_base/auth/v1/user'),
          headers: {'apikey': _key, 'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 7));
      }
      if (r.statusCode == 200) {
        final user = _map(r.body);
        if (user.isNotEmpty) {
          await _storage.write(key: _cachedUser, value: jsonEncode(user));
          return user;
        }
      }
      if (r.statusCode == 401) await _clear();
      return null;
    } on SocketException {
      return _readOfflineUser();
    } on TimeoutException {
      return _readOfflineUser();
    } on http.ClientException {
      return _readOfflineUser();
    }
  }

  /// Restores the last server-confirmed identity only when this device still has
  /// the locally stored session tokens. This is an offline UI session, not proof
  /// that Supabase would currently accept the session or authorize sensitive actions.
  Future<Map<String, dynamic>?> _readOfflineUser() async {
    final access = await _storage.read(key: _access);
    final refresh = await _storage.read(key: _refresh);
    if ((access == null || access.isEmpty) &&
        (refresh == null || refresh.isEmpty)) {
      return null;
    }
    final encoded = await _storage.read(key: _cachedUser);
    if (encoded == null || encoded.isEmpty) return null;
    final user = _map(encoded);
    if (user.isEmpty) return null;
    return {...user, '_offline_session': true};
  }

  /// Creates the user and asks Supabase Auth to send its email OTP.
  Future<void> signUp({required String username, required String email, required String password}) async {
    _requireGmail(email);
    final usernameError = validateVoidcoreUsername(username);
    if (usernameError != null) throw Exception(usernameError);
    await _ensureUsernameAvailable(username);
    if (password.length < 8) throw Exception('Password must be at least 8 characters.');
    final redirect = Uri.encodeComponent(redirectUrl);
    await _post('/auth/v1/signup?redirect_to=$redirect', {
      'email': email.trim(), 'password': password,
      'data': {'username': username.trim()},
    });
  }

  /// Sends a passwordless email OTP for an existing account.
  Future<void> sendLoginCode(String email) async {
    _requireGmail(email);
    await _post('/auth/v1/otp', {
      'email': email.trim(),
      'create_user': false,
    });
  }

  /// Confirms the six-digit email code for signup or passwordless sign-in.
  Future<void> verifyEmailCode({
    required String email,
    required String code,
    required String type,
  }) async {
    _requireGmail(email);
    if (!RegExp(r'^[0-9]{6} {
      throw ArgumentError.value(type, 'type', 'Unsupported email OTP type');
    }
    final session = await _post('/auth/v1/verify', {
      'email': email.trim(),
      'token': code.trim(),
      'type': type,
    });
    if (session['access_token'] is String) {
      await _save(session);
      return;
    }
    throw Exception('Email verified, but no session was returned. Please sign in.');
  }

  Future<void> verifyEmailLink(Uri uri) async {
    final fragment = Uri.splitQueryString(uri.fragment);
    final access = uri.queryParameters['access_token'] ?? fragment['access_token'];
    final refresh = uri.queryParameters['refresh_token'] ?? fragment['refresh_token'];
    if (access != null && access.isNotEmpty) {
      await _save({'access_token': access, if (refresh != null) 'refresh_token': refresh});
      return;
    }
    final hash = uri.queryParameters['token_hash'] ?? fragment['token_hash'];
    final type = uri.queryParameters['type'] ?? fragment['type'] ?? 'signup';
    if (hash == null || hash.isEmpty) {
      throw Exception('Verification link is incomplete or expired. Request a new email.');
    }
    final session = await _post('/auth/v1/verify', {'token_hash': hash, 'type': type});
    if (session['access_token'] is String) { await _save(session); }
    else { throw Exception('Email verified, but no sign-in session was returned. Please sign in.'); }
  }

  Future<void> signIn({required String email, required String password}) async {
    _requireGmail(email);
    late final Map<String, dynamic> d;
    try {
      d = await _post('/auth/v1/token?grant_type=password', {
        'email': email.trim(),
        'password': password,
      });
    } catch (error) {
      final message = error.toString().toLowerCase();
      if (message.contains('banned') ||
          message.contains('suspended') ||
          message.contains('user is banned') ||
          message.contains('user_banned')) {
        throw Exception(
          'Your account is currently suspended. Access to VOIDCORE has been temporarily restricted by an administrator. If you believe this is a mistake, please contact VOIDCORE Support.',
        );
      }
      rethrow;
    }
    final user = d['user'];
    if (user is Map && user['email_confirmed_at'] == null) {
      throw Exception('Email is not verified. Verify your address, then sign in again.');
    }
    await _save(d);
  }

  Future<void> sendPasswordReset(String email) async {
    _requireGmail(email);
    final redirect = Uri.encodeComponent(redirectUrl);
    await _post('/auth/v1/recover?redirect_to=$redirect', {'email': email.trim()});
  }


  /// Verifies a Supabase recovery OTP and updates the password using the resulting session.
  Future<void> resetPasswordWithCode({required String email, required String code, required String newPassword}) async {
    _requireGmail(email);
    if (!RegExp(r'^[0-9]{6}
    _requireGmail(email);
    final redirect = Uri.encodeComponent(redirectUrl);
    await _post('/auth/v1/resend?redirect_to=$redirect', {'type': 'signup', 'email': email.trim()});
  }

  Future<Map<String, dynamic>> updateUser(Map<String, dynamic> changes, {String? redirectTo}) async {
    if (changes['email'] is String) _requireGmail(changes['email'] as String);
    final token = await _getAccessToken();
    if (token == null) throw Exception('Sign in to edit your account.');
    final uri = Uri.parse('$_base/auth/v1/user').replace(queryParameters: redirectTo == null ? null : {'redirect_to': redirectTo});
    final r = await http.put(uri,
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode(changes));
    final d = _map(r.body);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw Exception(_friendlyAuthError(d));
    }
    return d;
  }

  Future<void> updateUsername(String username) async {
    await updateUser({'data': {'username': username.trim()}});
  }

  Future<void> updateEmail(String email) async {
    _requireGmail(email);
    await updateUser({'email': email.trim()}, redirectTo: redirectUrl);
  }

  Future<void> updatePassword(String password) async {
    await updateUser({'password': password});
  }

  /// Reads the signed-in user's own profile role; never trusts editable auth metadata.
  static const _ownerUserId = '94b075d7-2d97-40d0-86d8-22a1b075d473';

  /// The owner is identified by immutable Supabase Auth user ID.
  /// Other administrators must have role=admin in public.profiles.
  Future<bool> isAdmin() async {
    if (!isConfigured) return false;
    final user = await currentUser();
    if (user == null || user['_offline_session'] == true) return false;
    final id = user['id'];
    if (id is! String || id.isEmpty) return false;
    final metadata = user['user_metadata'];
    final username = metadata is Map
        ? (metadata['username'] ?? '').toString().toLowerCase()
        : '';
    if (id == _ownerUserId && username == 'voidemissaryx') return true;

    final token = await _getAccessToken();
    if (token == null) return false;
    final uri = Uri.parse('$_base/rest/v1/profiles').replace(
      queryParameters: {'select': 'role', 'id': 'eq.$id'},
    );
    final response = await http.get(uri, headers: {
      'apikey': _key,
      'Authorization': 'Bearer $token',
    });
    if (response.statusCode != 200) return false;
    final decoded = jsonDecode(response.body);
    return decoded is List && decoded.isNotEmpty &&
        decoded.first is Map && decoded.first['role'] == 'admin';
  }

  Future<Map<String, dynamic>> adminRequest(Map<String, dynamic> body) async {
    final token = await _getAccessToken();
    if (token == null) throw Exception('Sign in to continue.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/admin-users'),
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception((data['error'] ?? 'Admin request failed').toString());
    }
    return data;
  }

  /// Reads the public app policy without requiring a signed-in user.
  Future<bool?> publicForceUpdateEnabled() async {
    if (!isConfigured) return null;
    try {
      final response = await http.post(
        Uri.parse('$_base/rest/v1/rpc/get_voidcore_app_config'),
        headers: {'apikey': _key, 'Authorization': 'Bearer $_key', 'Content-Type': 'application/json'},
        body: '{}',
      ).timeout(const Duration(seconds: 7));
      if (response.statusCode != 200) return null;
      final data = _map(response.body);
      return data['force_update_enabled'] is bool ? data['force_update_enabled'] as bool : null;
    } catch (_) {
      return null;
    }
  }

  /// Fetches the centrally managed VPN policy for an authenticated app session.
  /// The Edge Function verifies the access token and returns only public service status.
  Future<Map<String, dynamic>> vpnServiceStatusRequest() {
    return adminServicesRequest({'action': 'get'});
  }

  Future<Map<String, dynamic>> adminServicesRequest(Map<String, dynamic> body) async {
    final token = await _getAccessToken();
    if (token == null) throw Exception('Sign in to continue.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/admin-services'),
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 8));
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception((data['error'] ?? 'Service control request failed').toString());
    }
    return data;
  }

  Future<void> signOut() async {
    final token = await _getAccessToken();
    try {
      if (token != null && isConfigured) {
        await http.post(Uri.parse('$_base/auth/v1/logout'), headers: {'apikey': _key, 'Authorization': 'Bearer $token'});
      }
    } finally { await _clear(); }
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    if (!isConfigured) throw Exception('Supabase is not configured in this build.');
    final r = await http.post(Uri.parse('$_base$path'),
      headers: {'apikey': _key, 'Content-Type': 'application/json'}, body: jsonEncode(body));
    final d = _map(r.body);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw Exception(_friendlyAuthError(d));
    }
    return d;
  }


  static void _requireGmail(String email) {
    final error = validateGmailAddress(email);
    if (error != null) throw Exception(error);
  }


  Future<void> _ensureUsernameAvailable(String username) async {
    final response = await http.post(
      Uri.parse('$_base/rest/v1/rpc/is_voidcore_username_available'),
      headers: {
        'apikey': _key,
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'p_username': username.trim()}),
    ).timeout(const Duration(seconds: 8));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Could not verify username availability. Please try again.');
    }
    final available = jsonDecode(response.body);
    if (available != true) {
      throw Exception('This username is already taken. Choose another username.');
    }
  }

  static String _friendlyAuthError(Map<String, dynamic> data) {
    final raw = [
      data['msg'], data['message'], data['error_description'],
      data['error'], data['code'], data['details'],
    ].whereType<Object>().join(' ').trim();
    final message = raw.toLowerCase();
    if (message.contains('profiles_username_lower_unique') ||
        message.contains('duplicate key') ||
        (message.contains('username') && (message.contains('already') || message.contains('unique')))) {
      return 'This username is already taken. Choose another username.';
    }
    if (message.contains('already registered') || message.contains('user already exists') || message.contains('email_exists')) {
      return 'An account with this email already exists. Sign in instead.';
    }
    if (message.contains('invalid email') || message.contains('email_address_invalid')) {
      return 'Email not valid. Enter a valid @gmail.com address.';
    }
    if (message.contains('password') && (message.contains('weak') || message.contains('short'))) {
      return 'Password is too weak. Use at least 8 characters.';
    }
    if (message.contains('invalid login credentials')) return 'Email or password is incorrect.';
    if (message.contains('email not confirmed')) return 'Email is not verified. Verify your address, then sign in again.';
    if (message.contains('expired') || message.contains('invalid token') || message.contains('otp')) {
      return 'Verification code is invalid or expired. Request a new code.';
    }
    if (message.contains('rate limit') || message.contains('too many requests')) {
      return 'Too many attempts. Please wait a moment and try again.';
    }
    return raw.isEmpty ? 'Something went wrong. Please try again.' : raw;
  }

  /// Returns a usable access token and transparently rotates expired/near-expiry sessions.
  /// A temporary network failure never deletes the locally stored refresh token.
  Future<String?> _getAccessToken({bool forceRefresh = false}) async {
    final access = await _storage.read(key: _access);
    final refresh = await _storage.read(key: _refresh);
    if (access == null || access.isEmpty) return null;

    var shouldRefresh = forceRefresh || refresh == null || refresh.isEmpty;
    if (!shouldRefresh) {
      try {
        final parts = access.split('.');
        if (parts.length != 3) {
          shouldRefresh = true;
        } else {
          final normalized = base64Url.normalize(parts[1]);
          final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
          final expiry = payload is Map ? payload['exp'] : null;
          shouldRefresh = expiry is! num ||
              DateTime.fromMillisecondsSinceEpoch(expiry.toInt() * 1000)
                  .isBefore(DateTime.now().add(const Duration(seconds: 60)));
        }
      } catch (_) {
        shouldRefresh = true;
      }
    }
    if (!shouldRefresh) return access;
    if (refresh == null || refresh.isEmpty) return access;

    try {
      final response = await http.post(
        Uri.parse('$_base/auth/v1/token?grant_type=refresh_token'),
        headers: {'apikey': _key, 'Content-Type': 'application/json'},
        body: jsonEncode({'refresh_token': refresh}),
      );
      final data = _map(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300 &&
          data['access_token'] is String && data['refresh_token'] is String) {
        await _save(data);
        return data['access_token'] as String;
      }
      if (response.statusCode == 400 || response.statusCode == 401) {
        await _clear();
        return null;
      }
      return access;
    } catch (_) {
      return access;
    }
  }

  Future<void> _save(Map<String, dynamic> d) async {
    if (d['access_token'] is String) await _storage.write(key: _access, value: d['access_token']);
    if (d['refresh_token'] is String) await _storage.write(key: _refresh, value: d['refresh_token']);
  }
  Future<void> _clear() async {
    await _storage.delete(key: _access);
    await _storage.delete(key: _refresh);
    await _storage.delete(key: _cachedUser);
  }
  static Map<String, dynamic> _map(String body) {
    try { final v = jsonDecode(body); return v is Map ? Map<String, dynamic>.from(v) : {}; }
    catch (_) { return {}; }
  }
}).hasMatch(code.trim())) throw Exception('Invalid verification code. Enter the 6-digit code from your email.');
    if (type != 'signup' && type != 'email') {
      throw ArgumentError.value(type, 'type', 'Unsupported email OTP type');
    }
    final session = await _post('/auth/v1/verify', {
      'email': email.trim(),
      'token': code.trim(),
      'type': type,
    });
    if (session['access_token'] is String) {
      await _save(session);
      return;
    }
    throw Exception('Email verified, but no session was returned. Please sign in.');
  }

  Future<void> verifyEmailLink(Uri uri) async {
    final fragment = Uri.splitQueryString(uri.fragment);
    final access = uri.queryParameters['access_token'] ?? fragment['access_token'];
    final refresh = uri.queryParameters['refresh_token'] ?? fragment['refresh_token'];
    if (access != null && access.isNotEmpty) {
      await _save({'access_token': access, if (refresh != null) 'refresh_token': refresh});
      return;
    }
    final hash = uri.queryParameters['token_hash'] ?? fragment['token_hash'];
    final type = uri.queryParameters['type'] ?? fragment['type'] ?? 'signup';
    if (hash == null || hash.isEmpty) {
      throw Exception('Verification link is incomplete or expired. Request a new email.');
    }
    final session = await _post('/auth/v1/verify', {'token_hash': hash, 'type': type});
    if (session['access_token'] is String) { await _save(session); }
    else { throw Exception('Email verified, but no sign-in session was returned. Please sign in.'); }
  }

  Future<void> signIn({required String email, required String password}) async {
    late final Map<String, dynamic> d;
    try {
      d = await _post('/auth/v1/token?grant_type=password', {
        'email': email.trim(),
        'password': password,
      });
    } catch (error) {
      final message = error.toString().toLowerCase();
      if (message.contains('banned') ||
          message.contains('suspended') ||
          message.contains('user is banned') ||
          message.contains('user_banned')) {
        throw Exception(
          'Your account is currently suspended. Access to VOIDCORE has been temporarily restricted by an administrator. If you believe this is a mistake, please contact VOIDCORE Support.',
        );
      }
      rethrow;
    }
    final user = d['user'];
    if (user is Map && user['email_confirmed_at'] == null) {
      throw Exception('Email is not verified. Verify your address, then sign in again.');
    }
    await _save(d);
  }

  Future<void> sendPasswordReset(String email) async {
    final redirect = Uri.encodeComponent(redirectUrl);
    await _post('/auth/v1/recover?redirect_to=$redirect', {'email': email.trim()});
  }

  Future<void> resendVerification(String email) async {
    final redirect = Uri.encodeComponent(redirectUrl);
    await _post('/auth/v1/resend?redirect_to=$redirect', {'type': 'signup', 'email': email.trim()});
  }

  Future<Map<String, dynamic>> updateUser(Map<String, dynamic> changes, {String? redirectTo}) async {
    final token = await _getAccessToken();
    if (token == null) throw Exception('Sign in to edit your account.');
    final uri = Uri.parse('$_base/auth/v1/user').replace(queryParameters: redirectTo == null ? null : {'redirect_to': redirectTo});
    final r = await http.put(uri,
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode(changes));
    final d = _map(r.body);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw Exception((d['msg'] ?? d['message'] ?? d['error_description'] ?? d['error'] ?? 'Could not update account').toString());
    }
    return d;
  }

  Future<void> updateUsername(String username) async {
    await updateUser({'data': {'username': username.trim()}});
  }

  Future<void> updateEmail(String email) async {
    await updateUser({'email': email.trim()}, redirectTo: redirectUrl);
  }

  Future<void> updatePassword(String password) async {
    await updateUser({'password': password});
  }

  /// Reads the signed-in user's own profile role; never trusts editable auth metadata.
  static const _ownerUserId = '94b075d7-2d97-40d0-86d8-22a1b075d473';

  /// The owner is identified by immutable Supabase Auth user ID.
  /// Other administrators must have role=admin in public.profiles.
  Future<bool> isAdmin() async {
    if (!isConfigured) return false;
    final user = await currentUser();
    if (user == null || user['_offline_session'] == true) return false;
    final id = user['id'];
    if (id is! String || id.isEmpty) return false;
    final metadata = user['user_metadata'];
    final username = metadata is Map
        ? (metadata['username'] ?? '').toString().toLowerCase()
        : '';
    if (id == _ownerUserId && username == 'voidemissaryx') return true;

    final token = await _getAccessToken();
    if (token == null) return false;
    final uri = Uri.parse('$_base/rest/v1/profiles').replace(
      queryParameters: {'select': 'role', 'id': 'eq.$id'},
    );
    final response = await http.get(uri, headers: {
      'apikey': _key,
      'Authorization': 'Bearer $token',
    });
    if (response.statusCode != 200) return false;
    final decoded = jsonDecode(response.body);
    return decoded is List && decoded.isNotEmpty &&
        decoded.first is Map && decoded.first['role'] == 'admin';
  }

  Future<Map<String, dynamic>> adminRequest(Map<String, dynamic> body) async {
    final token = await _getAccessToken();
    if (token == null) throw Exception('Sign in to continue.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/admin-users'),
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception((data['error'] ?? 'Admin request failed').toString());
    }
    return data;
  }

  /// Fetches the centrally managed VPN policy for an authenticated app session.
  /// The Edge Function verifies the access token and returns only public service status.
  Future<Map<String, dynamic>> vpnServiceStatusRequest() {
    return adminServicesRequest({'action': 'get'});
  }

  Future<Map<String, dynamic>> adminServicesRequest(Map<String, dynamic> body) async {
    final token = await _getAccessToken();
    if (token == null) throw Exception('Sign in to continue.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/admin-services'),
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 8));
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception((data['error'] ?? 'Service control request failed').toString());
    }
    return data;
  }

  Future<void> signOut() async {
    final token = await _getAccessToken();
    try {
      if (token != null && isConfigured) {
        await http.post(Uri.parse('$_base/auth/v1/logout'), headers: {'apikey': _key, 'Authorization': 'Bearer $token'});
      }
    } finally { await _clear(); }
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    if (!isConfigured) throw Exception('Supabase is not configured in this build.');
    final r = await http.post(Uri.parse('$_base$path'),
      headers: {'apikey': _key, 'Content-Type': 'application/json'}, body: jsonEncode(body));
    final d = _map(r.body);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw Exception((d['msg'] ?? d['message'] ?? d['error_description'] ?? d['error'] ?? 'Supabase error').toString());
    }
    return d;
  }

  /// Returns a usable access token and transparently rotates expired/near-expiry sessions.
  /// A temporary network failure never deletes the locally stored refresh token.
  Future<String?> _getAccessToken({bool forceRefresh = false}) async {
    final access = await _storage.read(key: _access);
    final refresh = await _storage.read(key: _refresh);
    if (access == null || access.isEmpty) return null;

    var shouldRefresh = forceRefresh || refresh == null || refresh.isEmpty;
    if (!shouldRefresh) {
      try {
        final parts = access.split('.');
        if (parts.length != 3) {
          shouldRefresh = true;
        } else {
          final normalized = base64Url.normalize(parts[1]);
          final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
          final expiry = payload is Map ? payload['exp'] : null;
          shouldRefresh = expiry is! num ||
              DateTime.fromMillisecondsSinceEpoch(expiry.toInt() * 1000)
                  .isBefore(DateTime.now().add(const Duration(seconds: 60)));
        }
      } catch (_) {
        shouldRefresh = true;
      }
    }
    if (!shouldRefresh) return access;
    if (refresh == null || refresh.isEmpty) return access;

    try {
      final response = await http.post(
        Uri.parse('$_base/auth/v1/token?grant_type=refresh_token'),
        headers: {'apikey': _key, 'Content-Type': 'application/json'},
        body: jsonEncode({'refresh_token': refresh}),
      );
      final data = _map(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300 &&
          data['access_token'] is String && data['refresh_token'] is String) {
        await _save(data);
        return data['access_token'] as String;
      }
      if (response.statusCode == 400 || response.statusCode == 401) {
        await _clear();
        return null;
      }
      return access;
    } catch (_) {
      return access;
    }
  }

  Future<void> _save(Map<String, dynamic> d) async {
    if (d['access_token'] is String) await _storage.write(key: _access, value: d['access_token']);
    if (d['refresh_token'] is String) await _storage.write(key: _refresh, value: d['refresh_token']);
  }
  Future<void> _clear() async {
    await _storage.delete(key: _access);
    await _storage.delete(key: _refresh);
    await _storage.delete(key: _cachedUser);
  }
  static Map<String, dynamic> _map(String body) {
    try { final v = jsonDecode(body); return v is Map ? Map<String, dynamic>.from(v) : {}; }
    catch (_) { return {}; }
  }
}).hasMatch(code.trim())) {
      throw Exception('Enter the 6-digit recovery code from your email.');
    }
    if (newPassword.length < 8) throw Exception('Password must be at least 8 characters.');
    final session = await _post('/auth/v1/verify', {
      'email': email.trim(),
      'token': code.trim(),
      'type': 'recovery',
    });
    if (session['access_token'] is! String) {
      throw Exception('Recovery code verified, but no session was returned. Request a new code.');
    }
    await _save(session);
    await updatePassword(newPassword);
  }

  Future<void> resendVerification(String email) async {
    _requireGmail(email);
    final redirect = Uri.encodeComponent(redirectUrl);
    await _post('/auth/v1/resend?redirect_to=$redirect', {'type': 'signup', 'email': email.trim()});
  }

  Future<Map<String, dynamic>> updateUser(Map<String, dynamic> changes, {String? redirectTo}) async {
    if (changes['email'] is String) _requireGmail(changes['email'] as String);
    final token = await _getAccessToken();
    if (token == null) throw Exception('Sign in to edit your account.');
    final uri = Uri.parse('$_base/auth/v1/user').replace(queryParameters: redirectTo == null ? null : {'redirect_to': redirectTo});
    final r = await http.put(uri,
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode(changes));
    final d = _map(r.body);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw Exception(_friendlyAuthError(d));
    }
    return d;
  }

  Future<void> updateUsername(String username) async {
    await updateUser({'data': {'username': username.trim()}});
  }

  Future<void> updateEmail(String email) async {
    _requireGmail(email);
    await updateUser({'email': email.trim()}, redirectTo: redirectUrl);
  }

  Future<void> updatePassword(String password) async {
    await updateUser({'password': password});
  }

  /// Reads the signed-in user's own profile role; never trusts editable auth metadata.
  static const _ownerUserId = '94b075d7-2d97-40d0-86d8-22a1b075d473';

  /// The owner is identified by immutable Supabase Auth user ID.
  /// Other administrators must have role=admin in public.profiles.
  Future<bool> isAdmin() async {
    if (!isConfigured) return false;
    final user = await currentUser();
    if (user == null || user['_offline_session'] == true) return false;
    final id = user['id'];
    if (id is! String || id.isEmpty) return false;
    final metadata = user['user_metadata'];
    final username = metadata is Map
        ? (metadata['username'] ?? '').toString().toLowerCase()
        : '';
    if (id == _ownerUserId && username == 'voidemissaryx') return true;

    final token = await _getAccessToken();
    if (token == null) return false;
    final uri = Uri.parse('$_base/rest/v1/profiles').replace(
      queryParameters: {'select': 'role', 'id': 'eq.$id'},
    );
    final response = await http.get(uri, headers: {
      'apikey': _key,
      'Authorization': 'Bearer $token',
    });
    if (response.statusCode != 200) return false;
    final decoded = jsonDecode(response.body);
    return decoded is List && decoded.isNotEmpty &&
        decoded.first is Map && decoded.first['role'] == 'admin';
  }

  Future<Map<String, dynamic>> adminRequest(Map<String, dynamic> body) async {
    final token = await _getAccessToken();
    if (token == null) throw Exception('Sign in to continue.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/admin-users'),
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception((data['error'] ?? 'Admin request failed').toString());
    }
    return data;
  }

  /// Reads the public app policy without requiring a signed-in user.
  Future<bool?> publicForceUpdateEnabled() async {
    if (!isConfigured) return null;
    try {
      final response = await http.post(
        Uri.parse('$_base/rest/v1/rpc/get_voidcore_app_config'),
        headers: {'apikey': _key, 'Authorization': 'Bearer $_key', 'Content-Type': 'application/json'},
        body: '{}',
      ).timeout(const Duration(seconds: 7));
      if (response.statusCode != 200) return null;
      final data = _map(response.body);
      return data['force_update_enabled'] is bool ? data['force_update_enabled'] as bool : null;
    } catch (_) {
      return null;
    }
  }

  /// Fetches the centrally managed VPN policy for an authenticated app session.
  /// The Edge Function verifies the access token and returns only public service status.
  Future<Map<String, dynamic>> vpnServiceStatusRequest() {
    return adminServicesRequest({'action': 'get'});
  }

  Future<Map<String, dynamic>> adminServicesRequest(Map<String, dynamic> body) async {
    final token = await _getAccessToken();
    if (token == null) throw Exception('Sign in to continue.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/admin-services'),
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 8));
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception((data['error'] ?? 'Service control request failed').toString());
    }
    return data;
  }

  Future<void> signOut() async {
    final token = await _getAccessToken();
    try {
      if (token != null && isConfigured) {
        await http.post(Uri.parse('$_base/auth/v1/logout'), headers: {'apikey': _key, 'Authorization': 'Bearer $token'});
      }
    } finally { await _clear(); }
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    if (!isConfigured) throw Exception('Supabase is not configured in this build.');
    final r = await http.post(Uri.parse('$_base$path'),
      headers: {'apikey': _key, 'Content-Type': 'application/json'}, body: jsonEncode(body));
    final d = _map(r.body);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw Exception(_friendlyAuthError(d));
    }
    return d;
  }


  static void _requireGmail(String email) {
    final error = validateGmailAddress(email);
    if (error != null) throw Exception(error);
  }


  Future<void> _ensureUsernameAvailable(String username) async {
    final response = await http.post(
      Uri.parse('$_base/rest/v1/rpc/is_voidcore_username_available'),
      headers: {
        'apikey': _key,
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'p_username': username.trim()}),
    ).timeout(const Duration(seconds: 8));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Could not verify username availability. Please try again.');
    }
    final available = jsonDecode(response.body);
    if (available != true) {
      throw Exception('This username is already taken. Choose another username.');
    }
  }

  static String _friendlyAuthError(Map<String, dynamic> data) {
    final raw = [
      data['msg'], data['message'], data['error_description'],
      data['error'], data['code'], data['details'],
    ].whereType<Object>().join(' ').trim();
    final message = raw.toLowerCase();
    if (message.contains('profiles_username_lower_unique') ||
        message.contains('duplicate key') ||
        (message.contains('username') && (message.contains('already') || message.contains('unique')))) {
      return 'This username is already taken. Choose another username.';
    }
    if (message.contains('already registered') || message.contains('user already exists') || message.contains('email_exists')) {
      return 'An account with this email already exists. Sign in instead.';
    }
    if (message.contains('invalid email') || message.contains('email_address_invalid')) {
      return 'Email not valid. Enter a valid @gmail.com address.';
    }
    if (message.contains('password') && (message.contains('weak') || message.contains('short'))) {
      return 'Password is too weak. Use at least 8 characters.';
    }
    if (message.contains('invalid login credentials')) return 'Email or password is incorrect.';
    if (message.contains('email not confirmed')) return 'Email is not verified. Verify your address, then sign in again.';
    if (message.contains('expired') || message.contains('invalid token') || message.contains('otp')) {
      return 'Verification code is invalid or expired. Request a new code.';
    }
    if (message.contains('rate limit') || message.contains('too many requests')) {
      return 'Too many attempts. Please wait a moment and try again.';
    }
    return raw.isEmpty ? 'Something went wrong. Please try again.' : raw;
  }

  /// Returns a usable access token and transparently rotates expired/near-expiry sessions.
  /// A temporary network failure never deletes the locally stored refresh token.
  Future<String?> _getAccessToken({bool forceRefresh = false}) async {
    final access = await _storage.read(key: _access);
    final refresh = await _storage.read(key: _refresh);
    if (access == null || access.isEmpty) return null;

    var shouldRefresh = forceRefresh || refresh == null || refresh.isEmpty;
    if (!shouldRefresh) {
      try {
        final parts = access.split('.');
        if (parts.length != 3) {
          shouldRefresh = true;
        } else {
          final normalized = base64Url.normalize(parts[1]);
          final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
          final expiry = payload is Map ? payload['exp'] : null;
          shouldRefresh = expiry is! num ||
              DateTime.fromMillisecondsSinceEpoch(expiry.toInt() * 1000)
                  .isBefore(DateTime.now().add(const Duration(seconds: 60)));
        }
      } catch (_) {
        shouldRefresh = true;
      }
    }
    if (!shouldRefresh) return access;
    if (refresh == null || refresh.isEmpty) return access;

    try {
      final response = await http.post(
        Uri.parse('$_base/auth/v1/token?grant_type=refresh_token'),
        headers: {'apikey': _key, 'Content-Type': 'application/json'},
        body: jsonEncode({'refresh_token': refresh}),
      );
      final data = _map(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300 &&
          data['access_token'] is String && data['refresh_token'] is String) {
        await _save(data);
        return data['access_token'] as String;
      }
      if (response.statusCode == 400 || response.statusCode == 401) {
        await _clear();
        return null;
      }
      return access;
    } catch (_) {
      return access;
    }
  }

  Future<void> _save(Map<String, dynamic> d) async {
    if (d['access_token'] is String) await _storage.write(key: _access, value: d['access_token']);
    if (d['refresh_token'] is String) await _storage.write(key: _refresh, value: d['refresh_token']);
  }
  Future<void> _clear() async {
    await _storage.delete(key: _access);
    await _storage.delete(key: _refresh);
    await _storage.delete(key: _cachedUser);
  }
  static Map<String, dynamic> _map(String body) {
    try { final v = jsonDecode(body); return v is Map ? Map<String, dynamic>.from(v) : {}; }
    catch (_) { return {}; }
  }
}).hasMatch(code.trim())) throw Exception('Invalid verification code. Enter the 6-digit code from your email.');
    if (type != 'signup' && type != 'email') {
      throw ArgumentError.value(type, 'type', 'Unsupported email OTP type');
    }
    final session = await _post('/auth/v1/verify', {
      'email': email.trim(),
      'token': code.trim(),
      'type': type,
    });
    if (session['access_token'] is String) {
      await _save(session);
      return;
    }
    throw Exception('Email verified, but no session was returned. Please sign in.');
  }

  Future<void> verifyEmailLink(Uri uri) async {
    final fragment = Uri.splitQueryString(uri.fragment);
    final access = uri.queryParameters['access_token'] ?? fragment['access_token'];
    final refresh = uri.queryParameters['refresh_token'] ?? fragment['refresh_token'];
    if (access != null && access.isNotEmpty) {
      await _save({'access_token': access, if (refresh != null) 'refresh_token': refresh});
      return;
    }
    final hash = uri.queryParameters['token_hash'] ?? fragment['token_hash'];
    final type = uri.queryParameters['type'] ?? fragment['type'] ?? 'signup';
    if (hash == null || hash.isEmpty) {
      throw Exception('Verification link is incomplete or expired. Request a new email.');
    }
    final session = await _post('/auth/v1/verify', {'token_hash': hash, 'type': type});
    if (session['access_token'] is String) { await _save(session); }
    else { throw Exception('Email verified, but no sign-in session was returned. Please sign in.'); }
  }

  Future<void> signIn({required String email, required String password}) async {
    late final Map<String, dynamic> d;
    try {
      d = await _post('/auth/v1/token?grant_type=password', {
        'email': email.trim(),
        'password': password,
      });
    } catch (error) {
      final message = error.toString().toLowerCase();
      if (message.contains('banned') ||
          message.contains('suspended') ||
          message.contains('user is banned') ||
          message.contains('user_banned')) {
        throw Exception(
          'Your account is currently suspended. Access to VOIDCORE has been temporarily restricted by an administrator. If you believe this is a mistake, please contact VOIDCORE Support.',
        );
      }
      rethrow;
    }
    final user = d['user'];
    if (user is Map && user['email_confirmed_at'] == null) {
      throw Exception('Email is not verified. Verify your address, then sign in again.');
    }
    await _save(d);
  }

  Future<void> sendPasswordReset(String email) async {
    final redirect = Uri.encodeComponent(redirectUrl);
    await _post('/auth/v1/recover?redirect_to=$redirect', {'email': email.trim()});
  }

  Future<void> resendVerification(String email) async {
    final redirect = Uri.encodeComponent(redirectUrl);
    await _post('/auth/v1/resend?redirect_to=$redirect', {'type': 'signup', 'email': email.trim()});
  }

  Future<Map<String, dynamic>> updateUser(Map<String, dynamic> changes, {String? redirectTo}) async {
    final token = await _getAccessToken();
    if (token == null) throw Exception('Sign in to edit your account.');
    final uri = Uri.parse('$_base/auth/v1/user').replace(queryParameters: redirectTo == null ? null : {'redirect_to': redirectTo});
    final r = await http.put(uri,
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode(changes));
    final d = _map(r.body);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw Exception((d['msg'] ?? d['message'] ?? d['error_description'] ?? d['error'] ?? 'Could not update account').toString());
    }
    return d;
  }

  Future<void> updateUsername(String username) async {
    await updateUser({'data': {'username': username.trim()}});
  }

  Future<void> updateEmail(String email) async {
    await updateUser({'email': email.trim()}, redirectTo: redirectUrl);
  }

  Future<void> updatePassword(String password) async {
    await updateUser({'password': password});
  }

  /// Reads the signed-in user's own profile role; never trusts editable auth metadata.
  static const _ownerUserId = '94b075d7-2d97-40d0-86d8-22a1b075d473';

  /// The owner is identified by immutable Supabase Auth user ID.
  /// Other administrators must have role=admin in public.profiles.
  Future<bool> isAdmin() async {
    if (!isConfigured) return false;
    final user = await currentUser();
    if (user == null || user['_offline_session'] == true) return false;
    final id = user['id'];
    if (id is! String || id.isEmpty) return false;
    final metadata = user['user_metadata'];
    final username = metadata is Map
        ? (metadata['username'] ?? '').toString().toLowerCase()
        : '';
    if (id == _ownerUserId && username == 'voidemissaryx') return true;

    final token = await _getAccessToken();
    if (token == null) return false;
    final uri = Uri.parse('$_base/rest/v1/profiles').replace(
      queryParameters: {'select': 'role', 'id': 'eq.$id'},
    );
    final response = await http.get(uri, headers: {
      'apikey': _key,
      'Authorization': 'Bearer $token',
    });
    if (response.statusCode != 200) return false;
    final decoded = jsonDecode(response.body);
    return decoded is List && decoded.isNotEmpty &&
        decoded.first is Map && decoded.first['role'] == 'admin';
  }

  Future<Map<String, dynamic>> adminRequest(Map<String, dynamic> body) async {
    final token = await _getAccessToken();
    if (token == null) throw Exception('Sign in to continue.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/admin-users'),
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception((data['error'] ?? 'Admin request failed').toString());
    }
    return data;
  }

  /// Fetches the centrally managed VPN policy for an authenticated app session.
  /// The Edge Function verifies the access token and returns only public service status.
  Future<Map<String, dynamic>> vpnServiceStatusRequest() {
    return adminServicesRequest({'action': 'get'});
  }

  Future<Map<String, dynamic>> adminServicesRequest(Map<String, dynamic> body) async {
    final token = await _getAccessToken();
    if (token == null) throw Exception('Sign in to continue.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/admin-services'),
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 8));
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception((data['error'] ?? 'Service control request failed').toString());
    }
    return data;
  }

  Future<void> signOut() async {
    final token = await _getAccessToken();
    try {
      if (token != null && isConfigured) {
        await http.post(Uri.parse('$_base/auth/v1/logout'), headers: {'apikey': _key, 'Authorization': 'Bearer $token'});
      }
    } finally { await _clear(); }
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    if (!isConfigured) throw Exception('Supabase is not configured in this build.');
    final r = await http.post(Uri.parse('$_base$path'),
      headers: {'apikey': _key, 'Content-Type': 'application/json'}, body: jsonEncode(body));
    final d = _map(r.body);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw Exception((d['msg'] ?? d['message'] ?? d['error_description'] ?? d['error'] ?? 'Supabase error').toString());
    }
    return d;
  }

  /// Returns a usable access token and transparently rotates expired/near-expiry sessions.
  /// A temporary network failure never deletes the locally stored refresh token.
  Future<String?> _getAccessToken({bool forceRefresh = false}) async {
    final access = await _storage.read(key: _access);
    final refresh = await _storage.read(key: _refresh);
    if (access == null || access.isEmpty) return null;

    var shouldRefresh = forceRefresh || refresh == null || refresh.isEmpty;
    if (!shouldRefresh) {
      try {
        final parts = access.split('.');
        if (parts.length != 3) {
          shouldRefresh = true;
        } else {
          final normalized = base64Url.normalize(parts[1]);
          final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
          final expiry = payload is Map ? payload['exp'] : null;
          shouldRefresh = expiry is! num ||
              DateTime.fromMillisecondsSinceEpoch(expiry.toInt() * 1000)
                  .isBefore(DateTime.now().add(const Duration(seconds: 60)));
        }
      } catch (_) {
        shouldRefresh = true;
      }
    }
    if (!shouldRefresh) return access;
    if (refresh == null || refresh.isEmpty) return access;

    try {
      final response = await http.post(
        Uri.parse('$_base/auth/v1/token?grant_type=refresh_token'),
        headers: {'apikey': _key, 'Content-Type': 'application/json'},
        body: jsonEncode({'refresh_token': refresh}),
      );
      final data = _map(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300 &&
          data['access_token'] is String && data['refresh_token'] is String) {
        await _save(data);
        return data['access_token'] as String;
      }
      if (response.statusCode == 400 || response.statusCode == 401) {
        await _clear();
        return null;
      }
      return access;
    } catch (_) {
      return access;
    }
  }

  Future<void> _save(Map<String, dynamic> d) async {
    if (d['access_token'] is String) await _storage.write(key: _access, value: d['access_token']);
    if (d['refresh_token'] is String) await _storage.write(key: _refresh, value: d['refresh_token']);
  }
  Future<void> _clear() async {
    await _storage.delete(key: _access);
    await _storage.delete(key: _refresh);
    await _storage.delete(key: _cachedUser);
  }
  static Map<String, dynamic> _map(String body) {
    try { final v = jsonDecode(body); return v is Map ? Map<String, dynamic>.from(v) : {}; }
    catch (_) { return {}; }
  }
}