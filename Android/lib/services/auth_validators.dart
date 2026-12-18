/// VOIDCORE account input validation.
///
/// VOIDCORE accounts intentionally accept Gmail addresses only.
String? validateGmailAddress(String? value) {
  final email = (value ?? '').trim();
  if (email.isEmpty) return 'Email is required.';
  final pattern = RegExp(
    r"^[A-Z0-9.!#\$%&'*+/=?^_`{|}~-]+@gmail\.com$",
    caseSensitive: false,
  );
  if (!pattern.hasMatch(email)) {
    final domain = email.contains('@') ? email.substring(email.lastIndexOf('@') + 1) : '';
    return domain.isEmpty || !domain.contains('.')
        ? 'Email not valid. Enter a valid Gmail address.'
        : 'Email provider not allowed. Use a @gmail.com address only.';
  }
  final local = email.substring(0, email.lastIndexOf('@'));
  if (local.startsWith('.') || local.endsWith('.') || local.contains('..')) {
    return 'Email not valid. Enter a valid Gmail address.';
  }
  return null;
}

String? validateVoidcoreUsername(String? value) {
  final username = (value ?? '').trim();
  if (username.isEmpty) return 'Username is required.';
  if (!RegExp(r'^[A-Za-z0-9_]{3,24}$').hasMatch(username)) {
    return 'Username must be 3–24 characters using letters, numbers or underscores.';
  }
  return null;
}
