import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/voidcore_auth.dart';
import '../services/auth_validators.dart';

/// Shared Microsoft-style, multi-step authentication for setup and Account.
class VoidcoreAuthFlow extends StatefulWidget {
  final VoidCallback onAuthenticated;
  final bool setupMode;
  const VoidcoreAuthFlow({super.key, required this.onAuthenticated, this.setupMode = false});

  @override
  State<VoidcoreAuthFlow> createState() => _VoidcoreAuthFlowState();
}

enum _AuthStep { signInIdentity, signInPassword, signUpIdentity, signUpCode, signUpPassword, forgotEmail, forgotCode }

class _VoidcoreAuthFlowState extends State<VoidcoreAuthFlow> with WidgetsBindingObserver {
  final _auth = VoidcoreAuthService();
  final _form = GlobalKey<FormState>();
  final _identifier = TextEditingController();
  final _email = TextEditingController();
  final _username = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  _AuthStep _step = _AuthStep.signInIdentity;
  bool _busy = false;
  bool _completed = false;
  bool _hidePassword = true;
  String? _message;

  static const _panel = Color(0xFF111019);
  static const _field = Color(0xFF211D2B);
  static const _accent = Color(0xFF7650C8);
  static const _border = Color(0xFF51465F);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    VoidcoreAuthService.authRevision.addListener(_checkOAuthSession);
    _checkOAuthSession();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      Future<void>.delayed(const Duration(milliseconds: 600), _checkOAuthSession);
    }
  }

  Future<void> _checkOAuthSession() async {
    try {
      final user = await _auth.currentUser();
      if (mounted && !_completed && (_step == _AuthStep.signInIdentity || _step == _AuthStep.signInPassword) && user != null && user['email_confirmed_at'] != null) {
        _completed = true;
        widget.onAuthenticated();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    VoidcoreAuthService.authRevision.removeListener(_checkOAuthSession);
    _identifier.dispose();
    _email.dispose();
    _username.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  String _error(Object e) => e.toString().replaceFirst('Exception: ', '');

  Future<void> _run(Future<void> Function() action, {String? success}) async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      await action();
      if (mounted && success != null) setState(() => _message = success);
    } catch (e) {
      if (mounted) setState(() => _message = _error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _oauth(String provider) => _run(
    () => _auth.signInWithOAuth(provider),
    success: 'Continue in your browser, then return to VOIDCORE.',
  );

  Future<void> _continue() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    switch (_step) {
      case _AuthStep.signInIdentity:
        setState(() { _step = _AuthStep.signInPassword; _message = null; });
        return;
      case _AuthStep.signInPassword:
        await _run(() async {
          await _auth.signInWithIdentifier(identifier: _identifier.text.trim(), password: _password.text);
          _completed = true;
          widget.onAuthenticated();
        });
        return;
      case _AuthStep.signUpIdentity:
        await _run(() async {
          await _auth.beginSignUp(username: _username.text.trim(), email: _email.text.trim());
          if (mounted) setState(() { _step = _AuthStep.signUpCode; _message = 'A 6-digit verification code was sent to your email.'; });
        });
        return;
      case _AuthStep.signUpCode:
        await _run(() async {
          await _auth.verifyPendingSignUpCode(email: _email.text.trim(), code: _code.text.trim());
          if (mounted) setState(() { _step = _AuthStep.signUpPassword; _message = 'Email verified. Now choose your password.'; });
        });
        return;
      case _AuthStep.signUpPassword:
        await _run(() async {
          await _auth.finishPendingSignUp(_password.text);
          _completed = true;
          widget.onAuthenticated();
        });
        return;
      case _AuthStep.forgotEmail:
        await _run(() async {
          await _auth.sendPasswordReset(_email.text.trim());
          if (mounted) setState(() { _step = _AuthStep.forgotCode; _message = 'If the account exists, a recovery code has been sent.'; });
        });
        return;
      case _AuthStep.forgotCode:
        await _run(() async {
          await _auth.resetPasswordWithCode(email: _email.text.trim(), code: _code.text.trim(), newPassword: _password.text);
          if (mounted) setState(() { _step = _AuthStep.signInPassword; _password.clear(); _confirm.clear(); _message = 'Password changed. Sign in with your new password.'; });
        });
        return;
    }
  }

  void _switch(_AuthStep step) => setState(() {
    _step = step;
    _message = null;
    _code.clear();
    _password.clear();
    _confirm.clear();
  });

  String get _title => switch (_step) {
    _AuthStep.signInIdentity => 'Sign in',
    _AuthStep.signInPassword => 'Enter your password',
    _AuthStep.signUpIdentity => 'Create your account',
    _AuthStep.signUpCode => 'Verify your email',
    _AuthStep.signUpPassword => 'Create a password',
    _AuthStep.forgotEmail => 'Forgot password?',
    _AuthStep.forgotCode => 'Reset your password',
  };

  InputDecoration _decoration(String label, IconData icon) => InputDecoration(
    labelText: label,
    labelStyle: const TextStyle(color: Color(0xFFB9AFC5)),
    prefixIcon: Icon(icon, color: const Color(0xFFB9AFC5)),
    filled: true,
    fillColor: _field,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _border)),
    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFB18AFF), width: 1.4)),
  );

  Widget _textField(TextEditingController controller, String label, IconData icon,
      {TextInputType? keyboard, String? Function(String?)? validator, bool obscure = false}) {
    return TextFormField(
      controller: controller, keyboardType: keyboard, obscureText: obscure && _hidePassword,
      autocorrect: false, style: const TextStyle(color: Colors.white),
      decoration: _decoration(label, icon).copyWith(
        suffixIcon: obscure ? IconButton(
          onPressed: () => setState(() => _hidePassword = !_hidePassword),
          icon: Icon(_hidePassword ? Icons.visibility_rounded : Icons.visibility_off_rounded, color: Colors.white70),
        ) : null,
      ),
      validator: validator,
    );
  }

  Widget _providerButton({required String label, required bool discord, required VoidCallback onTap}) {
    final background = discord ? const Color(0xFF5865F2) : Colors.white;
    final foreground = discord ? Colors.white : const Color(0xFF202124);
    return SizedBox(
      height: 52,
      width: double.infinity,
      child: OutlinedButton(
        onPressed: _busy ? null : onTap,
        style: OutlinedButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          side: BorderSide(color: discord ? const Color(0xFF5865F2) : const Color(0xFFE0E0E0)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (discord)
            const _DiscordMark(size: 23)
          else
            ShaderMask(shaderCallback: (bounds) => const LinearGradient(colors: [Color(0xFF4285F4), Color(0xFF34A853), Color(0xFFFBBC05), Color(0xFFEA4335)]).createShader(bounds), child: const Text('G', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900, color: Colors.white))),
          const SizedBox(width: 12),
          Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: foreground)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isSignIn = _step == _AuthStep.signInIdentity || _step == _AuthStep.signInPassword;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
        decoration: BoxDecoration(
          color: _panel, borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFF393047)),
          boxShadow: [BoxShadow(color: const Color(0xFF8B5CF6).withValues(alpha: .10), blurRadius: 30, offset: const Offset(0, 10))],
        ),
        child: Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(width: 36, height: 36, decoration: BoxDecoration(color: _accent, borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.bolt_rounded, color: Colors.white, size: 23)),
              const SizedBox(width: 11),
              const Text('VOIDCORE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 1.8, fontSize: 17)),
              const Spacer(),
              const Icon(Icons.shield_rounded, color: Color(0xFFB18AFF), size: 22),
            ]),
            const SizedBox(height: 28),
            Text(_title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              switch (_step) {
                _AuthStep.signInIdentity => 'Enter your email address or username to continue.',
                _AuthStep.signInPassword => 'Enter the password for your VOIDCORE account.',
                _AuthStep.signUpIdentity => 'Start with your email address and a unique username.',
                _AuthStep.signUpCode => 'Enter the 6-digit code sent to your email address.',
                _AuthStep.signUpPassword => 'Choose a password to secure your new account.',
                _AuthStep.forgotEmail => 'Enter the email address linked to your account.',
                _AuthStep.forgotCode => 'Enter the recovery code and your new password.',
              },
              style: const TextStyle(color: Colors.white70, height: 1.45),
            ),
            const SizedBox(height: 22),
            if (_step == _AuthStep.signInIdentity) ...[
              _textField(_identifier, 'Email or username', Icons.person_outline_rounded,
                validator: (v) {
                  final value = (v ?? '').trim();
                  if (value.isEmpty) return 'Enter your email or username.';
                  if (!value.contains('@') && !RegExp(r'^[A-Za-z0-9_]{3,24}$').hasMatch(value)) return 'Enter a valid email or username.';
                  if (value.contains('@')) return validateGmailAddress(value);
                  return null;
                }),
              const SizedBox(height: 18),
              SizedBox(height: 50, child: FilledButton(
                onPressed: _busy ? null : _continue,
                style: FilledButton.styleFrom(backgroundColor: _accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11))),
                child: const Text('Continue', style: TextStyle(fontWeight: FontWeight.w700)),
              )),
              const SizedBox(height: 18),
              Row(children: [const Expanded(child: Divider(color: _border)), Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('OR', style: TextStyle(color: Colors.white54, fontSize: 11, letterSpacing: 1.2))), const Expanded(child: Divider(color: _border))]),
              const SizedBox(height: 18),
              _providerButton(label: 'Continue with Google', discord: false, onTap: () => _oauth('google')),
              const SizedBox(height: 12),
              _providerButton(label: 'Continue with Discord', discord: true, onTap: () => _oauth('discord')),
              const SizedBox(height: 18),
              Center(child: Wrap(alignment: WrapAlignment.center, children: [
                const Text("Don't have account? ", style: TextStyle(color: Colors.white70)),
                GestureDetector(onTap: _busy ? null : () => _switch(_AuthStep.signUpIdentity),
                  child: const Text('Create one.', style: TextStyle(color: Color(0xFFB18AFF), fontWeight: FontWeight.w800))),
              ])),
            ] else if (_step == _AuthStep.signInPassword) ...[
              Text(_identifier.text.trim(), style: const TextStyle(color: Color(0xFFB18AFF), fontWeight: FontWeight.w700)),
              const SizedBox(height: 14),
              _textField(_password, 'Password', Icons.lock_outline_rounded, obscure: true,
                validator: (v) => (v ?? '').isNotEmpty ? null : 'Enter your password.'),
              Align(alignment: Alignment.centerRight, child: TextButton(
                onPressed: _busy ? null : () {
                  if (_identifier.text.contains('@')) _email.text = _identifier.text.trim();
                  _switch(_AuthStep.forgotEmail);
                },
                child: const Text('Forgot password?', style: TextStyle(color: Color(0xFFB18AFF))),
              )),
              SizedBox(height: 50, child: FilledButton(
                onPressed: _busy ? null : _continue,
                style: FilledButton.styleFrom(backgroundColor: _accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11))),
                child: const Text('Sign in', style: TextStyle(fontWeight: FontWeight.w700)),
              )),
              TextButton(onPressed: _busy ? null : () => _switch(_AuthStep.signInIdentity), child: const Text('Back')),
            ] else if (_step == _AuthStep.signUpIdentity) ...[
              _textField(_email, 'Email address', Icons.mail_outline_rounded, keyboard: TextInputType.emailAddress, validator: validateGmailAddress),
              const SizedBox(height: 13),
              _textField(_username, 'Username', Icons.alternate_email_rounded, validator: validateVoidcoreUsername),
              const SizedBox(height: 18),
              SizedBox(height: 50, child: FilledButton(
                onPressed: _busy ? null : _continue,
                style: FilledButton.styleFrom(backgroundColor: _accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11))),
                child: const Text('Continue', style: TextStyle(fontWeight: FontWeight.w700)),
              )),
              TextButton(onPressed: _busy ? null : () => _switch(_AuthStep.signInIdentity), child: const Text('Back to sign in')),
            ] else if (_step == _AuthStep.signUpCode) ...[
              Text(_email.text.trim(), style: const TextStyle(color: Color(0xFFB18AFF), fontWeight: FontWeight.w700)),
              _textField(_code, '6-digit verification code', Icons.mark_email_read_outlined,
                keyboard: TextInputType.number,
                validator: (v) => RegExp(r'^\d{6}$').hasMatch((v ?? '').trim()) ? null : 'Enter the 6-digit code.',
              ),
              const SizedBox(height: 18),
              SizedBox(height: 50, child: FilledButton(
                onPressed: _busy ? null : _continue,
                style: FilledButton.styleFrom(backgroundColor: _accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11))),
                child: const Text('Verify email', style: TextStyle(fontWeight: FontWeight.w700)),
              )),
            ] else if (_step == _AuthStep.signUpPassword) ...[
              _textField(_password, 'Password', Icons.lock_outline_rounded, obscure: true,
                validator: (v) => (v ?? '').length >= 8 ? null : 'Use at least 8 characters.'),
              const SizedBox(height: 13),
              _textField(_confirm, 'Confirm password', Icons.lock_reset_rounded, obscure: true,
                validator: (v) => v == _password.text ? null : 'Passwords do not match.'),
              const SizedBox(height: 18),
              SizedBox(height: 50, child: FilledButton(
                onPressed: _busy ? null : _continue,
                style: FilledButton.styleFrom(backgroundColor: _accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11))),
                child: const Text('Create account', style: TextStyle(fontWeight: FontWeight.w700)),
              )),
            ] else if (_step == _AuthStep.forgotEmail) ...[
              _textField(_email, 'Email address', Icons.mail_outline_rounded, keyboard: TextInputType.emailAddress, validator: validateGmailAddress),
              const SizedBox(height: 18),
              SizedBox(height: 50, child: FilledButton(
                onPressed: _busy ? null : _continue,
                style: FilledButton.styleFrom(backgroundColor: _accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11))),
                child: const Text('Send recovery code', style: TextStyle(fontWeight: FontWeight.w700)),
              )),
              TextButton(onPressed: _busy ? null : () => _switch(_AuthStep.signInPassword), child: const Text('Back to sign in')),
            ] else ...[
              _textField(_code, '6-digit recovery code', Icons.mark_email_read_outlined, keyboard: TextInputType.number,
                validator: (v) => RegExp(r'^\d{6}$').hasMatch((v ?? '').trim()) ? null : 'Enter the 6-digit code.'),
              const SizedBox(height: 13),
              _textField(_password, 'New password', Icons.lock_reset_rounded, obscure: true,
                validator: (v) => (v ?? '').length >= 8 ? null : 'Use at least 8 characters.'),
              const SizedBox(height: 13),
              _textField(_confirm, 'Confirm new password', Icons.lock_outline_rounded, obscure: true,
                validator: (v) => v == _password.text ? null : 'Passwords do not match.'),
              const SizedBox(height: 18),
              SizedBox(height: 50, child: FilledButton(
                onPressed: _busy ? null : _continue,
                style: FilledButton.styleFrom(backgroundColor: _accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11))),
                child: const Text('Reset password', style: TextStyle(fontWeight: FontWeight.w700)),
              )),
            ],
            if (_message != null) ...[
              const SizedBox(height: 14),
              Text(_message!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFD1B9FF), height: 1.4)),
            ],
            if (_busy) ...[
              const SizedBox(height: 12),
              const Center(child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFB18AFF))),
            ],
            if (_step == _AuthStep.signInPassword || _step == _AuthStep.signUpCode || _step == _AuthStep.signUpPassword || _step == _AuthStep.forgotCode)
              const SizedBox(height: 4),
            if (!isSignIn) const SizedBox(height: 4),
          ]),
        ),
      ),
    );
  }
}

class _DiscordMark extends StatelessWidget {
  final double size;
  const _DiscordMark({required this.size});
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(size, size), painter: _DiscordMarkPainter());
}

class _DiscordMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    final paint = Paint()..color = Colors.white;
    final path = Path()
      ..moveTo(5.2*s, 4.1*s)
      ..quadraticBezierTo(12*s, 1.2*s, 18.8*s, 4.1*s)
      ..quadraticBezierTo(22.5*s, 9.1*s, 22*s, 17*s)
      ..quadraticBezierTo(18.5*s, 20.4*s, 15.4*s, 21*s)
      ..lineTo(14.1*s, 18.9*s)
      ..quadraticBezierTo(17*s, 18.1*s, 18.4*s, 16.8*s)
      ..quadraticBezierTo(12*s, 20.1*s, 5.6*s, 16.8*s)
      ..quadraticBezierTo(7*s, 18.1*s, 9.9*s, 18.9*s)
      ..lineTo(8.6*s, 21*s)
      ..quadraticBezierTo(5.5*s, 20.4*s, 2*s, 17*s)
      ..quadraticBezierTo(1.5*s, 9.1*s, 5.2*s, 4.1*s)
      ..close();
    canvas.drawPath(path, paint);
    final eye = Paint()..color = const Color(0xFF5865F2);
    canvas.drawCircle(Offset(8.5*s, 11.5*s), 1.35*s, eye);
    canvas.drawCircle(Offset(15.5*s, 11.5*s), 1.35*s, eye);
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
