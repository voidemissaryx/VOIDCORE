import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../widgets/account_avatar.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/voidcore_auth.dart';
import 'voidcore_auth_flow.dart';
import '../services/auth_validators.dart';
import 'cf_accounts_page.dart';
import 'admin_dashboard_page.dart';
import 'my_payments_page.dart';
import 'commerce_pages.dart';
import 'connection_history_page.dart';
import '../state/app_state.dart';

class VoidcoreAccountPage extends StatefulWidget {
  const VoidcoreAccountPage({super.key});
  @override
  State<VoidcoreAccountPage> createState() => _VoidcoreAccountPageState();
}

class _VoidcoreAccountPageState extends State<VoidcoreAccountPage> with WidgetsBindingObserver {
  static const Color _buttonIconColor = Color(0xFFB18AFF);
  final _auth = VoidcoreAuthService();
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _verificationCode = TextEditingController();
  bool _creating = false, _busy = false, _hide = true, _loading = true, _forgotPassword = false;
  bool _avatarBusy = false;
  bool _isAdmin = false;
  bool _awaitingVerification = false;
  bool _signInCodeSent = false;
  bool _resetCodeSent = false;
  String? _message;
  Map<String, dynamic>? _user;
  Map<String, dynamic>? _entitlement;
  List<Map<String,dynamic>> _queuedPlans = [];
  bool _planLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    VoidcoreAuthService.authRevision.addListener(_load);
    _load();
  }

  Future<void> _load() async {
    try {
      final user = await _auth.currentUser();
      final isAdmin = user != null && await _auth.isAdmin();
      Map<String,dynamic>? entitlement;
      List<Map<String,dynamic>> queuedPlans=[];
      if(user!=null){
        try{
          final result=await _auth.commerceRequest({'action':'entitlement'});
          if(result['entitlement'] is Map) entitlement=Map<String,dynamic>.from(result['entitlement'] as Map);
          if(result['queuedPlans'] is List){
            queuedPlans=(result['queuedPlans'] as List)
              .whereType<Map>()
              .map((item)=>Map<String,dynamic>.from(item))
              .toList();
          }
        }catch(_){}
      }
      if (mounted) setState(() { _user = user; _isAdmin = isAdmin; _entitlement=entitlement; _queuedPlans=queuedPlans; _loading = false; _planLoading=false; });
    } catch (_) {
      if (mounted) setState(() { _loading = false; _planLoading=false; });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    VoidcoreAuthService.authRevision.removeListener(_load);
    _username.dispose(); _email.dispose(); _password.dispose(); _confirm.dispose(); _verificationCode.dispose();
    super.dispose();
  }

  String _error(Object error) => error.toString().replaceFirst('Exception: ', '');

  String _formatPlanBytes(int bytes){
    if(bytes>=1024*1024*1024) return '${(bytes/(1024*1024*1024)).toStringAsFixed(2)} GB';
    return '${(bytes/(1024*1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _cancelGiftCardPlan() async {
    final confirmed=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        title:const Text('Cancel gift-card plan?'),
        content:const Text('Your account will return to the Free plan immediately. Your Free daily quota will be reset to 500 MB. This cannot be undone.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Keep plan')),
          FilledButton(
            style:FilledButton.styleFrom(backgroundColor:Colors.red),
            onPressed:()=>Navigator.pop(dialogContext,true),
            child:const Text('Cancel plan'),
          ),
        ],
      ),
    );
    if(confirmed!=true)return;
    await _run(() async {
      await _auth.commerceRequest({'action':'cancel-gift-card-plan'});
      await _load();
      final nextPlan=(_entitlement?['plan_name']??'Free').toString();
      return nextPlan.toLowerCase()=='free'
        ? 'Your gift-card plan has been cancelled. You are now on Free.'
        : 'Your gift-card plan has been cancelled. $nextPlan is now active.';
    });
  }

  Widget _yourPlanCard(ThemeData theme,ColorScheme scheme){
    final plan=(_entitlement?['plan_name']??'Free').toString();
    final volume=(_entitlement?['volume_bytes'] as num?)?.toInt()??524288000;
    final used=(_entitlement?['used_bytes'] as num?)?.toInt()??0;
    final remaining=(volume-used).clamp(0,volume).toInt();
    final expiry=DateTime.tryParse((_entitlement?['expires_at']??'').toString());
    const tehranOffset=Duration(hours:3,minutes:30);
    final tehranNow=DateTime.now().toUtc().add(tehranOffset);
    final tehranExpiry=expiry?.toUtc().add(tehranOffset);
    final todayTehran=DateTime.utc(tehranNow.year,tehranNow.month,tehranNow.day);
    final expiryTehranDate=tehranExpiry==null?null:
      DateTime.utc(tehranExpiry.year,tehranExpiry.month,tehranExpiry.day);
    final days=plan.toLowerCase()=='free'||expiryTehranDate==null?null:
      expiryTehranDate.difference(todayTehran).inDays.clamp(0,36500);
    final giftActive=(_entitlement?['activation_source']??'').toString()=='gift_card' &&
      plan.toLowerCase()!='free' && (expiry==null||expiry.toUtc().isAfter(DateTime.now().toUtc()));
    return Card(
      child:Padding(
        padding:const EdgeInsets.all(16),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            Icon(Icons.workspace_premium_rounded,color:scheme.primary),
            const SizedBox(width:9),
            Text('Your Plan',style:theme.textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w800)),
            const Spacer(),
            if(_planLoading)const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)),
          ]),
          const SizedBox(height:14),
          if(!_planLoading)...[
            Text(plan,style:theme.textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900,color:scheme.primary)),
            const SizedBox(height:12),
            Row(children:[
              Expanded(child:_planMetric('Remaining volume',_formatPlanBytes(remaining))),
              Expanded(child:_planMetric('Used volume',_formatPlanBytes(used))),
            ]),
            const SizedBox(height:10),
            Row(children:[
              Expanded(child:_planMetric('Plan volume',_formatPlanBytes(volume))),
              Expanded(child:_planMetric('Days remaining',days==null?'Daily reset':'$days days')),
            ]),
            if(giftActive)...[
              const SizedBox(height:14),
              SizedBox(width:double.infinity,child:OutlinedButton.icon(
                onPressed:_busy?null:_cancelGiftCardPlan,
                icon:const Icon(Icons.cancel_outlined,color:Colors.red),
                label:const Text('Cancel Plan',style:TextStyle(color:Colors.red,fontWeight:FontWeight.w800)),
                style:OutlinedButton.styleFrom(side:BorderSide(color:Colors.red.withValues(alpha:.45))),
              )),
            ],
            if(_queuedPlans.isNotEmpty)...[
              const SizedBox(height:16),
              Text('Reserved Plans',style:theme.textTheme.titleSmall?.copyWith(fontWeight:FontWeight.w900)),
              const SizedBox(height:8),
              for(final queued in _queuedPlans)
                Padding(
                  padding:const EdgeInsets.only(bottom:8),
                  child:Container(
                    padding:const EdgeInsets.all(12),
                    decoration:BoxDecoration(
                      color:scheme.primary.withValues(alpha:.07),
                      borderRadius:BorderRadius.circular(13),
                      border:Border.all(color:scheme.primary.withValues(alpha:.16)),
                    ),
                    child:Row(children:[
                      Icon(Icons.schedule_rounded,color:scheme.primary,size:20),
                      const SizedBox(width:10),
                      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                        Text((queued['plan_name']??'Subscription').toString(),style:const TextStyle(fontWeight:FontWeight.w800)),
                        Text('${_formatPlanBytes(((queued['volume_bytes'] as num?)?.toInt()??0))} · Starts after the current plan',style:theme.textTheme.bodySmall?.copyWith(color:scheme.onSurfaceVariant)),
                      ])),
                      const Text('QUEUED',style:TextStyle(fontSize:10,fontWeight:FontWeight.w900,color:Color(0xFFB18AFF))),
                    ]),
                  ),
                ),
            ],
          ]else
            const Padding(padding:EdgeInsets.symmetric(vertical:10),child:Text('Loading plan details...')),
        ]),
      ),
    );
  }

  Widget _planMetric(String label,String value)=>Column(
    crossAxisAlignment:CrossAxisAlignment.start,
    children:[
      Text(label,style:const TextStyle(fontSize:11,color:Colors.grey)),
      const SizedBox(height:3),
      Text(value,style:const TextStyle(fontWeight:FontWeight.w800)),
    ],
  );

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() { _busy = true; _message = null; });
    try {
      if (_creating) {
        await _auth.signUp(username: _username.text, email: _email.text, password: _password.text);
        if (mounted) setState(() {
          _creating = false;
          _awaitingVerification = true;
          _message = 'Check your inbox for the 6-digit verification code. Also check Spam or Junk.';
        });
      } else {
        await _auth.signIn(email: _email.text.trim(), password: _password.text);
        final user = await _auth.currentUser();
        final isAdmin = user != null && await _auth.isAdmin();
        if (mounted) setState(() { _user = user; _isAdmin = isAdmin; _password.clear(); });
      }
    } catch (e) {
      if (mounted) setState(() => _message = _error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() { _busy = true; _message = null; });
    try {
      await _auth.signInWithGoogle();
      if (mounted) setState(() => _message = 'Complete Google sign-in in your browser, then return to VOIDCORE.');
    } catch (e) {
      if (mounted) setState(() => _message = _error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    final email = (_user?['email'] ?? _email.text).toString();
    if (email.isEmpty) return;
    await _run(() async {
      if (_signInCodeSent) {
        await _auth.sendSignInCode(email);
        return 'A new sign-in code was sent. Check Inbox and Spam/Junk.';
      }
      await _auth.resendVerification(email);
      return 'A new 6-digit verification email was requested. Check Inbox and Spam/Junk.';
    });
  }

  Future<void> _verifySignInCode() async {
    final code = _verificationCode.text.trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(code)) {
      setState(() => _message = 'Enter the 6-digit sign-in code from your email.');
      return;
    }
    await _run(() async {
      await _auth.verifySignInCode(email: _email.text.trim(), code: code);
      final user = await _auth.currentUser();
      final isAdmin = user != null && await _auth.isAdmin();
      if (mounted) setState(() {
        _user = user;
        _isAdmin = isAdmin;
        _signInCodeSent = false;
        _verificationCode.clear();
      });
      return 'You are now signed in to VOIDCORE.';
    });
  }

  Future<void> _verifyCode() async {
    final code = _verificationCode.text.trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(code)) {
      setState(() => _message = 'Enter the 6-digit code from your email.');
      return;
    }
    await _run(() async {
      await _auth.verifyEmailCode(
        email: _email.text.trim(),
        code: code,
        type: 'signup',
      );
      final user = await _auth.currentUser();
      final isAdmin = user != null && await _auth.isAdmin();
      if (mounted) setState(() {
        _user = user;
        _isAdmin = isAdmin;
        _awaitingVerification = false;
        _verificationCode.clear();
      });
      return 'Email verified. Your VOIDCORE account is ready.';
    });
  }

  Future<void> _sendPasswordReset() async {
    final email = _email.text.trim();
    final emailError = validateGmailAddress(email);
    if (emailError != null) {
      setState(() => _message = emailError);
      return;
    }
    await _run(() async {
      await _auth.sendPasswordReset(email);
      if (mounted) setState(() => _resetCodeSent = true);
      return 'A 6-digit password recovery code has been sent. Check Inbox and Spam/Junk.';
    });
  }

  Future<void> _completePasswordReset() async {
    final code = _verificationCode.text.trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(code)) {
      setState(() => _message = 'Enter the 6-digit recovery code from your email.');
      return;
    }
    if (_password.text.length < 8) {
      setState(() => _message = 'Use at least 8 characters for your new password.');
      return;
    }
    if (_password.text != _confirm.text) {
      setState(() => _message = 'Passwords do not match.');
      return;
    }
    await _run(() async {
      await _auth.resetPasswordWithCode(email: _email.text.trim(), code: code, newPassword: _password.text);
      final user = await _auth.currentUser();
      if (mounted) setState(() {
        _user = user;
        _forgotPassword = false;
        _resetCodeSent = false;
        _verificationCode.clear();
        _password.clear();
        _confirm.clear();
      });
      return 'Your password has been changed successfully.';
    });
  }

  Future<void> _run(Future<String> Function() action) async {
    setState(() { _busy = true; _message = null; });
    try {
      final message = await action();
      if (mounted) setState(() => _message = message);
    } catch (e) {
      if (mounted) setState(() => _message = _error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editField({
    required String title,
    required String label,
    required String initial,
    required String success,
    required Future<void> Function(String) save,
    String? Function(String?)? validate,
    bool obscure = false,
  }) async {
    final controller = TextEditingController(text: initial);
    final form = GlobalKey<FormState>();
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Form(key: form, child: TextFormField(
          controller: controller, autofocus: true, obscureText: obscure,
          autocorrect: false, decoration: InputDecoration(labelText: label),
          validator: validate,
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(AppScope.read(context).appearanceText('account', 'cancelButton', 'Cancel'))),
          FilledButton(onPressed: () {
            if (form.currentState!.validate()) Navigator.pop(dialogContext, controller.text.trim());
          }, child: Text(AppScope.read(context).appearanceText('account', 'saveButton', 'Save'))),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.isEmpty) return;
    await _run(() async {
      await save(value);
      await _load();
      return success;
    });
  }

  Future<void> _editUsername(String current) => _editField(
    title: 'Change username', label: 'New username', initial: current,
    success: 'Username updated.',
    validate: validateVoidcoreUsername,
    save: _auth.updateUsername,
  );

  Future<void> _editEmail(String current) => _editField(
    title: 'Change email', label: 'New email address', initial: current,
    success: 'Confirmation email sent. Your new email will be active after verification.',
    validate: validateGmailAddress,
    save: _auth.updateEmail,
  );

  Future<void> _editPassword() async {
    final password = TextEditingController();
    final confirm = TextEditingController();
    final form = GlobalKey<FormState>();
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Change password'),
        content: Form(key: form, child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextFormField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'New password'),
            validator: (v) => (v ?? '').length >= 8 ? null : 'Use at least 8 characters.'),
          const SizedBox(height: 12),
          TextFormField(controller: confirm, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm password'),
            validator: (v) => v == password.text ? null : 'Passwords do not match.'),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () { if (form.currentState!.validate()) Navigator.pop(dialogContext, password.text); }, child: Text(AppScope.read(context).appearanceText('account', 'saveButton', 'Update'))),
        ],
      ),
    );
    password.dispose(); confirm.dispose();
    if (value == null) return;
    await _run(() async { await _auth.updatePassword(value); return 'Password updated successfully.'; });
  }

  Future<void> _pickAvatar() async {
    try {
      final file = await FilePicker.pickFile(type: FileType.image);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) throw Exception('Could not read the selected image.');
      final ext = (file.extension ?? '').toLowerCase();
      final mime = switch (ext) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        'jpg' || 'jpeg' => 'image/jpeg',
        _ => '',
      };
      if (mime.isEmpty) throw Exception('Choose a JPG, PNG, or WEBP image.');
      setState(() => _avatarBusy = true);
      await _auth.uploadAvatar(bytes, extension: ext, mime: mime);
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profile photo updated.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_error(e))));
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

  Future<void> _removeAvatar() async {
    await _run(() async {
      await _auth.removeAvatar();
      await _load();
      return 'Profile photo removed.';
    });
  }

  Future<void> _signOut() async {
    await _run(() async {
      await _auth.signOut();
      if (mounted) setState(() => _user = null);
      return 'You have been signed out.';
    });
  }

  InputDecoration _authDecoration(String label, IconData icon) => InputDecoration(
    labelText: label, labelStyle: const TextStyle(color: Color(0xFFB9AFC5)),
    prefixIcon: Icon(icon, color: const Color(0xFFB9AFC5)),
    filled: true, fillColor: const Color(0xFF211D2B),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF51465F))),
    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFB18AFF), width: 1.4)),
  );

  Widget _authTextField({required TextEditingController controller, required String label,
    required IconData icon, TextInputType? keyboardType, String? Function(String?)? validator}) =>
    TextFormField(controller: controller, keyboardType: keyboardType, autocorrect: false,
      style: const TextStyle(color: Colors.white), decoration: _authDecoration(label, icon), validator: validator);

  Widget _authModeButton(String label, bool selected, VoidCallback onPressed) => OutlinedButton(
    onPressed: _busy ? null : onPressed,
    style: OutlinedButton.styleFrom(foregroundColor: Colors.white,
      backgroundColor: selected ? const Color(0xFF7650C8) : const Color(0xFF211D2B),
      side: BorderSide(color: selected ? const Color(0xFF9C7AE8) : const Color(0xFF51465F)),
      padding: const EdgeInsets.symmetric(vertical: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
    child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)));

  Widget _primaryAuthButton({required String label, required bool busy, required VoidCallback onPressed}) =>
    SizedBox(width: double.infinity, height: 48,
      child: FilledButton(onPressed: busy ? null : onPressed,
        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF7650C8), foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        child: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
          : Text(label, style: const TextStyle(fontWeight: FontWeight.w700))));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final appState = AppScope.of(context);
    final metadata = _user?['user_metadata'];
    final username = metadata is Map ? (metadata['username'] ?? 'VOIDCORE User').toString() : 'VOIDCORE User';
    final email = (_user?['email'] ?? '').toString();
    final verified = _user?['email_confirmed_at'] != null;

    if (!_loading && _user == null && VoidcoreAuthService.isConfigured) {
      return Scaffold(
        appBar: AppBar(title: const Text('VOIDCORE Account')),
        body: SafeArea(child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(padding: const EdgeInsets.all(20), child: VoidcoreAuthFlow(onAuthenticated: _load)),
        ))),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text((appState.appearanceFor('account')['title'] ?? (_user == null ? 'VOIDCORE Account' : 'Account Settings')).toString())),
      body: SafeArea(child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(20), children: [
              if (!VoidcoreAuthService.isConfigured)
                const Card(child: Padding(padding: EdgeInsets.all(20), child: Text('Account service is not configured in this build.')))
              else if (_user != null) ...[
                Card(clipBehavior: Clip.antiAlias, child: Column(children: [
                  Container(height: 76, decoration: BoxDecoration(gradient: LinearGradient(
                    begin: Alignment.topLeft, end: Alignment.bottomRight,
                    colors: [scheme.primary.withValues(alpha: .85), scheme.tertiary.withValues(alpha: .48), scheme.surfaceContainerHigh],
                  ))),
                  Transform.translate(offset: const Offset(0, -38), child: Column(children: [
                    Stack(alignment: Alignment.bottomRight, children: [
                      AccountAvatar(name: username, photoUrl: (metadata is Map ? metadata['avatar_url'] : null)?.toString(), radius: 43, backgroundColor: const Color(0xFF251642)),
                      Material(color: scheme.primary, shape: const CircleBorder(), child: InkWell(
                        customBorder: const CircleBorder(), onTap: _avatarBusy ? null : _pickAvatar,
                        child: Padding(padding: const EdgeInsets.all(8), child: _avatarBusy
                          ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2))
                          : Icon(Symbols.camera_alt_rounded, size: 17, color: _buttonIconColor)),
                      )),
                    ]),
                    const SizedBox(height: 10),
                    Text(username, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text(email, style: theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                      Chip(avatar: Icon(verified ? Symbols.verified_rounded : Symbols.mark_email_unread_rounded, size: 18,
                        color: verified ? Colors.green : scheme.onSurfaceVariant),
                        label: Text(verified ? 'VERIFIED' : 'NOT VERIFIED')),
                      if ((metadata is Map ? metadata['avatar_url'] : null) != null)
                        ActionChip(avatar: const Icon(Symbols.delete_outline_rounded, size: 17, color: _buttonIconColor), label: const Text('Remove photo'),
                          onPressed: _avatarBusy || _busy ? null : _removeAvatar),
                    ]),
                  ])),
                  const SizedBox(height: 0),
                ])),
                const SizedBox(height: 16),
                _yourPlanCard(theme,scheme),
                const SizedBox(height: 16),
                Card(child: Column(children: [
                  ListTile(leading: const Icon(Symbols.alternate_email_rounded, color: _buttonIconColor), title: Text(appState.appearanceText('account', 'usernameLabel', 'Username')),
                    subtitle: Text(username), trailing: const Icon(Symbols.edit_rounded, color: _buttonIconColor),
                    onTap: _busy ? null : () => _editUsername(username)),
                  const Divider(height: 1),
                  ListTile(leading: const Icon(Symbols.mail_outline_rounded, color: _buttonIconColor), title: Text(appState.appearanceText('account', 'emailLabel', 'Email address')),
                    subtitle: Text(email), trailing: const Icon(Symbols.edit_rounded, color: _buttonIconColor),
                    onTap: _busy ? null : () => _editEmail(email)),
                  const Divider(height: 1),
                  ListTile(leading: const Icon(Symbols.lock_reset_rounded, color: _buttonIconColor), title: Text(appState.appearanceText('account', 'passwordLabel', 'Password')),
                    subtitle: Text(appState.appearanceText('account', 'changePassword', 'Change your account password')), trailing: const Icon(Symbols.chevron_right_rounded, color: _buttonIconColor),
                    onTap: _busy ? null : _editPassword),
                  if (!verified) ...[
                    const Divider(height: 1),
                    ListTile(leading: const Icon(Symbols.mark_email_unread_rounded, color: _buttonIconColor), title: Text(appState.appearanceText('account', 'resendVerification', 'Resend verification email')),
                      onTap: _busy ? null : _resend),
                  ],
                  const Divider(height: 1),
                  ListTile(leading: const Icon(Symbols.cloud_done_rounded, color: _buttonIconColor), title: Text(appState.appearanceText('account', 'cloudflareVerification', 'Cloudflare Verification')),
                    subtitle: const Text('Verify one API token for VOIDCORE'), trailing: const Icon(Symbols.chevron_right_rounded, color: _buttonIconColor),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CfAccountsPage()))),
                  const Divider(height: 1),
                  ListTile(
                    leading: Icon(Symbols.card_giftcard_rounded, color: _buttonIconColor),
                    title: const Text('Redeem', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Redeem a VOIDCORE gift card code'),
                    trailing: const Icon(Symbols.chevron_right_rounded, color: _buttonIconColor),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const RedeemPage()),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: Icon(Symbols.history_rounded, color: _buttonIconColor),
                    title: const Text('Connection History', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Review your recent VPN sessions'),
                    trailing: const Icon(Symbols.chevron_right_rounded, color: _buttonIconColor),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const ConnectionHistoryPage()),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: Icon(Symbols.shopping_bag_rounded, color: _buttonIconColor),
                    title: const Text('My Orders', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('View your order drafts on this device'),
                    trailing: const Icon(Symbols.chevron_right_rounded, color: _buttonIconColor),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const MyOrdersPage()),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: Icon(Symbols.receipt_long_rounded, color: _buttonIconColor),
                    title: const Text('My Payments', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('View your own payment history'),
                    trailing: const Icon(Symbols.chevron_right_rounded, color: _buttonIconColor),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const MyPaymentsPage()),
                    ),
                  ),
                  if (_isAdmin) ...[
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(Symbols.admin_panel_settings_rounded, color: _buttonIconColor),
                      title: const Text('Admin Dashboard', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: const Text('Manage VOIDCORE'),
                      trailing: const Icon(Symbols.chevron_right_rounded, color: _buttonIconColor),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const AdminDashboardPage()),
                      ),
                    ),
                  ],
                  const Divider(height: 1),
                  Container(
                    decoration: BoxDecoration(
                      color: scheme.error.withValues(alpha: .10),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: scheme.error.withValues(alpha: .18)),
                    ),
                    child: ListTile(
                      leading: Icon(Symbols.logout_rounded, color: scheme.error),
                      title: Text(
                        appState.appearanceText('account', 'signOut', 'Sign Out'),
                        style: TextStyle(color: scheme.error, fontWeight: FontWeight.w800),
                      ),
                      onTap: _busy ? null : _signOut,
                    ),
                  ),
                ])),
              ] else ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
                  decoration: BoxDecoration(
                    color: const Color(0xFF111019),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFF393047)),
                    boxShadow: [BoxShadow(color: const Color(0xFF8B5CF6).withValues(alpha: .10), blurRadius: 32, offset: const Offset(0, 12))],
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Container(width: 34, height: 34, decoration: BoxDecoration(
                        color: const Color(0xFF7650C8), borderRadius: BorderRadius.circular(10)),
                        child: const Icon(Symbols.bolt_rounded, color: Colors.white, size: 22)),
                      const SizedBox(width: 10),
                      const Text('VOIDCORE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 1.8, fontSize: 17)),
                    ]),
                    const SizedBox(height: 28),
                    Text(_awaitingVerification || _signInCodeSent ? AppScope.read(context).appearanceText('account', 'emailVerificationTitle', 'Verify your email') : _forgotPassword ? AppScope.read(context).appearanceText('account', 'resetPassword', 'Reset your password') : _creating ? AppScope.read(context).appearanceText('account', 'createAccount', 'Create account') : AppScope.read(context).appearanceText('account', 'welcomeBack', 'Welcome back'),
                      style: theme.textTheme.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 7),
                    Text(_awaitingVerification || _signInCodeSent ? AppScope.read(context).appearanceText('account', 'verificationCodeHint', 'Enter the 6-digit security code sent to your email.') :
                      _forgotPassword ? (_resetCodeSent ? 'Enter the recovery code and choose a new password.' : 'We will send a 6-digit recovery code to your email.') :
                      _creating ? 'Your VOIDCORE ID keeps your account and VPN access in sync.' : 'Sign in to continue to your VOIDCORE account.',
                      style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white70, height: 1.45)),
                    const SizedBox(height: 24),
                    if (_awaitingVerification || _signInCodeSent) ...[
                      TextField(controller: _verificationCode, keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done, maxLength: 6,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 25, letterSpacing: 8, fontWeight: FontWeight.w700),
                        decoration: InputDecoration(counterText: '', hintText: '••••••',
                          hintStyle: const TextStyle(color: Colors.white38, letterSpacing: 8),
                          filled: true, fillColor: const Color(0xFF211D2B),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF51465F)))),
                      ),
                      const SizedBox(height: 16),
                      _primaryAuthButton(label: _signInCodeSent ? AppScope.read(context).appearanceText('account', 'verifyEmail', 'Verify and sign in') : AppScope.read(context).appearanceText('account', 'verifyEmail', 'Verify email'), busy: _busy, onPressed: _signInCodeSent ? _verifySignInCode : _verifyCode),
                      TextButton(onPressed: _busy ? null : _resend, child: Text(AppScope.read(context).appearanceText('account', 'resendCode', 'Resend code'))),
                      TextButton(onPressed: _busy ? null : () => setState(() { _awaitingVerification = false; _signInCodeSent = false; _verificationCode.clear(); _message = null; }), child: Text(AppScope.read(context).appearanceText('account', 'backButton', 'Back'))),
                    ] else ...[
                      if (!_forgotPassword) ...[
                        Row(children: [
                          Expanded(child: _authModeButton('Sign in', !_creating, () => setState(() { _creating = false; _forgotPassword = false; _message = null; }))),
                          const SizedBox(width: 8),
                          Expanded(child: _authModeButton('Sign up', _creating, () => setState(() { _creating = true; _forgotPassword = false; _message = null; }))),
                        ]),
                        const SizedBox(height: 20),
                      ] else
                        Align(alignment: Alignment.centerLeft, child: TextButton.icon(
                          onPressed: _busy ? null : () => setState(() { _forgotPassword = false; _resetCodeSent = false; _message = null; }),
                          icon: const Icon(Icons.arrow_back, color: _buttonIconColor), label: Text(AppScope.read(context).appearanceText('account', 'backButton', 'Back to sign in')))),
                      Form(key: _form, child: Column(children: [
                        if (_creating && !_forgotPassword) ...[
                          _authTextField(controller: _username, label: AppScope.read(context).appearanceText('account', 'usernameLabel', 'Username'), icon: Symbols.person_outline_rounded,
                            validator: validateVoidcoreUsername),
                          const SizedBox(height: 13),
                        ],
                        _authTextField(controller: _email, label: AppScope.read(context).appearanceText('account', 'emailLabel', 'Email address'), icon: Symbols.mail_outline_rounded,
                          keyboardType: TextInputType.emailAddress,
                          validator: validateGmailAddress),
                        if (!_forgotPassword) ...[
                          const SizedBox(height: 13),
                          TextFormField(controller: _password, obscureText: _hide, style: const TextStyle(color: Colors.white),
                            decoration: _authDecoration('Password', Symbols.lock_outline_rounded).copyWith(
                              suffixIcon: IconButton(color: _buttonIconColor,
                                icon: Icon(_hide ? Symbols.visibility_rounded : Symbols.visibility_off_rounded),
                                onPressed: () => setState(() => _hide = !_hide))),
                            validator: (v) => (v ?? '').length >= 8 ? null : 'Use at least 8 characters.'),
                          if (_creating) ...[
                            const SizedBox(height: 13),
                            TextFormField(controller: _confirm, obscureText: true, style: const TextStyle(color: Colors.white),
                              decoration: _authDecoration('Confirm password', Symbols.lock_reset_rounded),
                              validator: (v) => v == _password.text ? null : 'Passwords do not match.'),
                          ],
                        ],
                        if (_forgotPassword && _resetCodeSent) ...[
                          const SizedBox(height: 13),
                          TextFormField(controller: _verificationCode, keyboardType: TextInputType.number, maxLength: 6,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            style: const TextStyle(color: Colors.white, letterSpacing: 4),
                            decoration: _authDecoration('6-digit recovery code', Symbols.mark_email_read_rounded).copyWith(counterText: ''),
                            validator: (v) => RegExp(r'^[0-9]{6}$').hasMatch((v ?? '').trim()) ? null : 'Enter the 6-digit code.'),
                          const SizedBox(height: 13),
                          TextFormField(controller: _password, obscureText: true, style: const TextStyle(color: Colors.white),
                            decoration: _authDecoration('New password', Symbols.lock_reset_rounded),
                            validator: (v) => (v ?? '').length >= 8 ? null : 'Use at least 8 characters.'),
                          const SizedBox(height: 13),
                          TextFormField(controller: _confirm, obscureText: true, style: const TextStyle(color: Colors.white),
                            decoration: _authDecoration('Confirm password', Symbols.lock_outline_rounded),
                            validator: (v) => v == _password.text ? null : 'Passwords do not match.'),
                        ],
                      ])),
                      const SizedBox(height: 18),
                      if (!_creating && !_forgotPassword && !_awaitingVerification && !_signInCodeSent) ...[
                        SizedBox(
                          height: 50,
                          child: OutlinedButton(
                            onPressed: _busy ? null : _signInWithGoogle,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              backgroundColor: const Color(0xFF17151F),
                              side: const BorderSide(color: Color(0xFF51465F)),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                            ),
                            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Image.network('https://developers.google.com/identity/images/g-logo.png', width: 20, height: 20,
                                errorBuilder: (_, __, ___) => const Text('G', style: TextStyle(color: Color(0xFF4285F4), fontWeight: FontWeight.w900, fontSize: 20))),
                              const SizedBox(width: 12),
                              const Text('Continue with Google', style: TextStyle(fontWeight: FontWeight.w700)),
                            ]),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(children: [const Expanded(child: Divider(color: Color(0xFF393047))), Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('OR', style: TextStyle(color: Colors.white54, fontSize: 11, letterSpacing: 1.2))), const Expanded(child: Divider(color: Color(0xFF393047)))]),
                        const SizedBox(height: 18),
                      ],
                      if (_message != null && _message!.startsWith('Your account is currently suspended.'))
                        Container(padding: const EdgeInsets.all(14), margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(color: const Color(0xFF3A2028), borderRadius: BorderRadius.circular(12)),
                          child: Text(_message!, style: const TextStyle(color: Color(0xFFFFB7C1)))),
                      if (_message != null && !_message!.startsWith('Your account is currently suspended.'))
                        Padding(padding: const EdgeInsets.only(bottom: 14),
                          child: Text(_message!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFD1B9FF)))),
                      _primaryAuthButton(label: _forgotPassword ? (_resetCodeSent ? 'Reset password' : 'Send recovery code') : _creating ? 'Create account' : 'Sign in',
                        busy: _busy, onPressed: _forgotPassword ? (_resetCodeSent ? _completePasswordReset : _sendPasswordReset) : _submit),
                      if (!_creating && !_forgotPassword && !_signInCodeSent)
                        Align(alignment: Alignment.centerRight,
                          child: TextButton(onPressed: _busy ? null : () => setState(() { _forgotPassword = true; _resetCodeSent = false; _verificationCode.clear(); _password.clear(); _confirm.clear(); _message = null; }),
                            child: Text(AppScope.read(context).appearanceText('account', 'forgotPassword', 'Forgot password?')))),
                    ],
                    const SizedBox(height: 18),
                    const Divider(color: Color(0xFF393047), height: 1),
                    const SizedBox(height: 14),
                    Text(AppScope.read(context).appearanceText('account', 'secureAccess', 'SECURE ACCESS · VOIDCORE ID'), textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF8D829B), fontSize: 10, letterSpacing: 1.3, fontWeight: FontWeight.w700)),
                  ]),
                ),
                const SizedBox(height: 18),
              ],
              if (_message != null && _user != null) Padding(padding: const EdgeInsets.only(top: 12),
                child: Text(_message!, textAlign: TextAlign.center)),
            ]),
      ))),
    );
  }
}
