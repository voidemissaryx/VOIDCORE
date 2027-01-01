import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:pointycastle/digests/sha256.dart';
import 'package:url_launcher/url_launcher.dart';
import 'auth_validators.dart';

class VoidcoreAuthService {
  static final ValueNotifier<int> authRevision = ValueNotifier<int>(0);
  static const _url = String.fromEnvironment('SUPABASE_URL', defaultValue: 'https://fbbnyljizuddnyfslerv.supabase.co');
  static const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY', defaultValue: 'sb_publishable_WJPxfHiiOS6FjxVuKVE63A_cFeej76u');
  static const _access = 'voidcore.auth.access';
  static const _refresh = 'voidcore.auth.refresh';
  static const _cachedUser = 'voidcore.auth.cached_user';
  static const _oauthVerifier = 'voidcore.auth.google_pkce_verifier';
  static const _oauthProvider = 'voidcore.auth.oauth_provider';
  static const _deviceIdKey = 'voidcore.presence.device_id';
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

  static const _pendingSignupEmail = 'voidcore.auth.pending_signup_email';
  static const _pendingSignupUsername = 'voidcore.auth.pending_signup_username';

  /// Creates a pending email-verified account using a random temporary password.
  /// The user chooses their real password only after verifying the email OTP.
  Future<void> beginSignUp({required String username, required String email}) async {
    final random = math.Random.secure();
    final temporaryPassword = base64UrlEncode(List<int>.generate(48, (_) => random.nextInt(256)));
    await signUp(username: username, email: email, password: temporaryPassword);
    await _storage.write(key: _pendingSignupEmail, value: email.trim());
    await _storage.write(key: _pendingSignupUsername, value: username.trim());
  }

  Future<void> verifyPendingSignUpCode({required String email, required String code}) async {
    final pendingEmail = await _storage.read(key: _pendingSignupEmail);
    if (pendingEmail == null || pendingEmail.toLowerCase() != email.trim().toLowerCase()) {
      throw Exception('Your sign-up session expired. Start again.');
    }
    await verifyEmailCode(email: email, code: code, type: 'signup');
  }

  Future<void> finishPendingSignUp(String password) async {
    if (password.length < 8) throw Exception('Password must be at least 8 characters.');
    final pendingEmail = await _storage.read(key: _pendingSignupEmail);
    if (pendingEmail == null || pendingEmail.isEmpty) throw Exception('Your sign-up session expired. Start again.');
    await updatePassword(password);
    await _storage.delete(key: _pendingSignupEmail);
    await _storage.delete(key: _pendingSignupUsername);
  }

  /// Signs in with an email address or username without revealing the account email.
  Future<void> signInWithIdentifier({required String identifier, required String password}) async {
    if (!isConfigured) throw Exception('Account service is not configured.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/auth-identity'),
      headers: {'apikey': _key, 'Content-Type': 'application/json'},
      body: jsonEncode({'action': 'sign-in', 'identifier': identifier.trim(), 'password': password}),
    ).timeout(const Duration(seconds: 20));
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = (data['error'] ?? 'Email or username and password are incorrect.').toString();
      if (message.toLowerCase().contains('suspended') || message.toLowerCase().contains('banned')) {
        throw Exception('Your account is currently suspended. Contact VOIDCORE Support.');
      }
      throw Exception(message);
    }
    if (data['access_token'] is! String || data['refresh_token'] is! String) {
      throw Exception('Sign-in did not return a valid session.');
    }
    await _save(data);
  }

  Future<void> sendPasswordResetForIdentifier(String identifier) async {
    final response = await http.post(
      Uri.parse('$_base/functions/v1/auth-identity'),
      headers: {'apikey': _key, 'Content-Type': 'application/json'},
      body: jsonEncode({'action': 'password-reset', 'identifier': identifier.trim()}),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Could not request password recovery. Please try again.');
    }
  }

  /// Sends a one-time email code for passwordless sign-in without creating a new user.
  Future<void> sendSignInCode(String email) async {
    _requireGmail(email);
    await _post('/auth/v1/otp', {'email': email.trim(), 'create_user': false});
  }

  /// Confirms a six-digit email sign-in code and stores the returned session.
  Future<void> verifySignInCode({required String email, required String code}) async {
    await verifyEmailCode(email: email, code: code, type: 'email');
    final user = await currentUser();
    if (user == null || user['email_confirmed_at'] == null) {
      await _clear();
      throw Exception('Email is not verified. Complete email verification before signing in.');
    }
  }

  /// Confirms the six-digit email code for signup or passwordless sign-in.
  Future<void> verifyEmailCode({
    required String email,
    required String code,
    required String type,
  }) async {
    _requireGmail(email);
    if (!RegExp(r'^[0-9]{6}$').hasMatch(code.trim())) {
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

  /// Starts a supported social OAuth provider using PKCE.
  Future<void> signInWithOAuth(String provider) async {
    if (!isConfigured) throw Exception('Account service is not configured.');
    if (!const {'google', 'discord'}.contains(provider)) throw Exception('Unsupported sign-in provider.');
    final random = math.Random.secure();
    final verifier = base64UrlEncode(List<int>.generate(64, (_) => random.nextInt(256))).replaceAll('=', '');
    final challenge = base64UrlEncode(SHA256Digest().process(Uint8List.fromList(utf8.encode(verifier)))).replaceAll('=', '');
    await _storage.write(key: '$_oauthVerifier.$provider', value: verifier);
    await _storage.write(key: _oauthProvider, value: provider);
    final uri = Uri.parse('$_base/auth/v1/authorize').replace(queryParameters: {
      'provider': provider,
      'redirect_to': redirectUrl,
      'code_challenge': challenge,
      'code_challenge_method': 's256',
    });
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched) {
      await _storage.delete(key: '$_oauthVerifier.$provider');
      throw Exception('Could not open $provider sign-in. Please try again.');
    }
  }

  /// Preferred public-facing name from the linked identity provider.
  /// The account's unique VOIDCORE username remains unchanged.
  static String displayNameForUser(Map<String, dynamic>? user) {
    if (user == null) return 'VOIDCORE User';
    final metadata = user['user_metadata'];
    final appMetadata = user['app_metadata'];
    final provider = (appMetadata is Map ? appMetadata['provider'] : null)?.toString().toLowerCase() ?? '';
    final identities = user['identities'];
    Map? identityData;
    if (identities is List) {
      for (final identity in identities) {
        if (identity is Map && (identity['provider']?.toString().toLowerCase() == provider || identityData == null)) {
          final data = identity['identity_data'];
          if (data is Map) identityData = data;
          if (identity['provider']?.toString().toLowerCase() == provider) break;
        }
      }
    }
    String pick(Iterable<dynamic> values) {
      for (final value in values) {
        final text = value?.toString().trim() ?? '';
        if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
      }
      return '';
    }
    if (metadata is Map) {
      final external = provider == 'discord'
          ? pick([metadata['global_name'], metadata['preferred_username'], metadata['name'], identityData?['global_name'], identityData?['username'], identityData?['preferred_username'], identityData?['full_name']])
          : pick([metadata['full_name'], metadata['name'], identityData?['full_name'], identityData?['name']]);
      if (external.isNotEmpty) return external;
      final username = pick([metadata['username']]);
      if (username.isNotEmpty) return username;
    }
    return 'VOIDCORE User';
  }

  Future<void> signInWithGoogle() => signInWithOAuth('google');
  Future<void> signInWithDiscord() => signInWithOAuth('discord');

  /// Exchanges the one-time OAuth authorization code for a Supabase session.
  Future<void> completeOAuthSignIn(Uri uri) async {
    final provider = (await _storage.read(key: _oauthProvider) ?? 'google').toLowerCase();
    final verifierKey = '$_oauthVerifier.$provider';
    final providerError = uri.queryParameters['error_description'] ?? uri.queryParameters['error'];
    if (providerError != null && providerError.isNotEmpty) {
      await _storage.delete(key: verifierKey);
      await _storage.delete(key: _oauthProvider);
      throw Exception(providerError);
    }
    final code = uri.queryParameters['code'];
    if (code == null || code.isEmpty) throw Exception('Google sign-in callback did not contain an authorization code.');
    final verifier = await _storage.read(key: verifierKey);
    if (verifier == null || verifier.isEmpty) throw Exception('Google sign-in expired. Please try again.');
    final session = await _post('/auth/v1/token?grant_type=pkce', {
      'auth_code': code,
      'code_verifier': verifier,
    });
    if (session['access_token'] is! String || session['refresh_token'] is! String) {
      throw Exception('Google sign-in did not return a valid session.');
    }
    await _save(session);
    await _storage.delete(key: verifierKey);
    await _storage.delete(key: _oauthProvider);
    final user = await currentUser();
    if (user == null || user['email_confirmed_at'] == null) {
      await _clear();
      throw Exception('Google account email could not be verified.');
    }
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
    if (!RegExp(r'^[0-9]{6}$').hasMatch(code.trim())) {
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

  Future<String> uploadAvatar(Uint8List bytes, {required String extension, required String mime}) async {
    if (!isConfigured) throw Exception('Account service is not configured.');
    if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) throw Exception('Choose an image smaller than 5 MB.');
    final user = await currentUser();
    final id = user?['id']?.toString() ?? '';
    if (id.isEmpty || user?['_offline_session'] == true) throw Exception('Sign in with an active internet connection to change your photo.');
    final token = await _getAccessToken();
    if (token == null) throw Exception('Your session expired. Sign in again.');
    final safeExtension = extension.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (!const {'jpg', 'jpeg', 'png', 'webp'}.contains(safeExtension)) throw Exception('Use a JPG, PNG, or WEBP image.');
    final path = '$id/avatar.$safeExtension';
    final response = await http.post(
      Uri.parse('$_base/storage/v1/object/avatars/$path'),
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': mime, 'x-upsert': 'true'},
      body: bytes,
    ).timeout(const Duration(minutes: 1));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = _map(response.body);
      throw Exception((detail['message'] ?? detail['error'] ?? 'Avatar upload failed').toString());
    }
    final url = '$_base/storage/v1/object/public/avatars/$path?v=${DateTime.now().millisecondsSinceEpoch}';
    await updateUser({'data': {'avatar_url': url}});
    final updated = await currentUser();
    if (updated != null) await _storage.write(key: _cachedUser, value: jsonEncode(updated));
    return url;
  }

  Future<void> removeAvatar() async {
    await updateUser({'data': {'avatar_url': null}});
    final updated = await currentUser();
    if (updated != null) await _storage.write(key: _cachedUser, value: jsonEncode(updated));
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
    try {
      final access = await adminRequest({'action': 'my-access'});
      final permissions = access['permissions'];
      return permissions is Map &&
          (permissions['full_access'] == true || permissions['show_admin_panel'] == true);
    } catch (_) {
      return false;
    }
  }

  /// Reports this installation's app version to the signed-in account metadata.
  Future<void> reportAppVersion(String version) async {
    final token = await _getAccessToken();
    if (token == null || !isConfigured) return;
    try {
      await http.post(
        Uri.parse('$_base/functions/v1/admin-users'),
        headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'action': 'app-version', 'appVersion': version}),
      ).timeout(const Duration(seconds: 8));
    } catch (_) {
      // Version reporting is best-effort and must not interrupt app startup.
    }
  }

  Future<String> _presenceDeviceId() async {
    var id = await _storage.read(key: _deviceIdKey);
    if (id != null && id.length == 36 && id.contains('-')) return id;
    final random = math.Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    id = '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
    await _storage.write(key: _deviceIdKey, value: id);
    return id;
  }

  /// Reports this installation independently, allowing several devices on one account.
  Future<void> updateVpnPresence(bool online) async {
    final token = await _getAccessToken();
    if (token == null || !isConfigured) return;
    try {
      await http.post(
        Uri.parse('$_base/functions/v1/admin-users'),
        headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({
          'action': 'presence', 'online': online,
          'deviceId': await _presenceDeviceId(), 'platform': 'android',
        }),
      ).timeout(const Duration(seconds: 7));
    } catch (_) {
      // Presence is best-effort and must never interrupt a VPN session.
    }
  }
  /// Returns only the aggregate count of accounts with a fresh VPN heartbeat.
  Future<int?> getOnlineUserCount() async {
    final token = await _getAccessToken();
    if (token == null || !isConfigured) return null;
    final response = await http.post(
      Uri.parse('$_base/functions/v1/admin-users'),
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode({'action': 'online-count'}),
    ).timeout(const Duration(seconds: 7));
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception((data['error'] ?? 'Could not load connected users').toString());
    }
    return (data['count'] as num?)?.toInt() ?? 0;
  }

  Future<String?> accessTokenForApi() => _getAccessToken();

  /// Uploads a private card-to-card receipt under the signed-in user's storage folder.
  Future<void> uploadPaymentReceipt(String objectPath, Uint8List bytes, String contentType) async {
    if (!isConfigured) throw Exception('Supabase is not configured in this build.');
    if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
      throw Exception('Receipt image must be between 1 byte and 5 MB.');
    }
    if (!['image/jpeg', 'image/png', 'image/webp'].contains(contentType)) {
      throw Exception('Unsupported receipt image type.');
    }
    final token = await _getAccessToken();
    if (token == null) throw Exception('Sign in to continue.');
    final encodedPath = objectPath.split('/').map(Uri.encodeComponent).join('/');
    final response = await http.post(
      Uri.parse('$_base/storage/v1/object/payment-receipts/$encodedPath'),
      headers: {
        'apikey': _key,
        'Authorization': 'Bearer $token',
        'Content-Type': contentType,
        'x-upsert': 'false',
      },
      body: bytes,
    ).timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final data = _map(response.body);
      throw Exception((data['message'] ?? data['error'] ?? 'Receipt upload failed').toString());
    }
  }

  /// Calls the authenticated commerce Edge Function. All commerce writes are
  /// validated server-side; the client never writes wallet balances directly.
  Future<Map<String, dynamic>> commerceRequest(Map<String, dynamic> body) async {
    if (!isConfigured) throw Exception('Supabase is not configured in this build.');
    final token = await _getAccessToken();
    if (token == null) throw Exception('Sign in to continue.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/commerce'),
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 15));
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception((data['error'] ?? 'Commerce request failed').toString());
    }
    return data;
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

  /// Reads the public shared appearance configuration for every app user.
  Future<Map<String, dynamic>> publicAppearanceRequest() async {
    if (!isConfigured) throw Exception('Supabase is not configured in this build.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/admin-appearance'),
      headers: {'apikey': _key, 'Authorization': 'Bearer $_key', 'Content-Type': 'application/json'},
      body: jsonEncode({'action': 'get'}),
    ).timeout(const Duration(seconds: 8));
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception((data['error'] ?? 'Could not load shared appearance').toString());
    }
    return data;
  }

  /// Reads or updates shared appearance settings; the Edge Function verifies admin role.
  Future<Map<String, dynamic>> adminAppearanceRequest(Map<String, dynamic> body) async {
    final token = await _getAccessToken();
    if (token == null || !isConfigured) throw Exception('Sign in to continue.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/admin-appearance'),
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 10));
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception((data['error'] ?? 'Appearance settings request failed').toString());
    }
    return data;
  }

  /// Reads the public DNS catalog; no user session is required.
  Future<List<Map<String, dynamic>>> publicDnsCatalogRequest() async {
    if (!isConfigured) throw Exception('Supabase is not configured in this build.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/dns-catalog'),
      headers: {'apikey': _key, 'Authorization': 'Bearer $_key', 'Content-Type': 'application/json'},
      body: jsonEncode({'action': 'public-get'}),
    ).timeout(const Duration(seconds: 8));
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception((data['error'] ?? 'Could not load DNS providers').toString());
    }
    return (data['providers'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  /// Admin-only DNS catalog management.
  Future<Map<String, dynamic>> adminDnsCatalogRequest(Map<String, dynamic> body) async {
    final token = await _getAccessToken();
    if (token == null || !isConfigured) throw Exception('Sign in to continue.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/dns-catalog'),
      headers: {'apikey': _key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 10));
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception((data['error'] ?? 'DNS catalog request failed').toString());
    }
    return data;
  }

  /// Stores or retrieves the signed-in user's encrypted Cloudflare credential.
  /// The Edge Function encrypts at rest and returns the token only to this same user.
  Future<Map<String, dynamic>> cloudflareCredentialRequest(
    Map<String, dynamic> body,
  ) async {
    final token = await _getAccessToken();
    if (token == null) throw Exception('Sign in to continue.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/cloudflare-credential'),
      headers: {
        'apikey': _key,
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 12));
    final data = _map(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception((data['error'] ?? 'Cloudflare credential request failed').toString());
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
    await updateVpnPresence(false);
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
    authRevision.value++;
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
