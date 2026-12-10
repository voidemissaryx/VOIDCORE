import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../services/voidcore_auth.dart';
import '../state/app_state.dart';

const _defaults = <String, dynamic>{
  'home': {'title': 'VOIDCORE', 'subtitle': 'Your connection, your freedom.', 'fontSize': 18, 'scale': 100, 'accent': '#9B72F2'},
  'connection': {'title': 'Connection', 'subtitle': 'Secure connection status', 'fontSize': 18, 'scale': 100, 'accent': '#9B72F2'},
  'account': {'title': 'Account', 'subtitle': 'Manage your VOIDCORE ID', 'fontSize': 18, 'scale': 100, 'accent': '#9B72F2'},
  'settings': {'title': 'Settings', 'subtitle': 'Configure your experience', 'fontSize': 18, 'scale': 100, 'accent': '#9B72F2'},
  'navigation': {'title': 'VOIDCORE VPN', 'subtitle': 'Navigation menu', 'fontSize': 18, 'scale': 100, 'accent': '#9B72F2'},
};

class AdminAppearancePage extends StatefulWidget {
  const AdminAppearancePage({super.key});
  @override
  State<AdminAppearancePage> createState() => _AdminAppearancePageState();
}

class _AdminAppearancePageState extends State<AdminAppearancePage> {
  final _auth = VoidcoreAuthService();
  final _title = TextEditingController();
  final _subtitle = TextEditingController();
  final _componentText = TextEditingController();
  String _textKey = 'connectedUsersTitle';
  static const _textFields = <String, Map<String, String>>{
    'home': {
      'connectedUsersTitle':'Connected Users title','connectedUsersSubtitle':'Connected Users description','connectedUsersLoading':'Connected Users loading','connectedUsersSignedOut':'Connected Users signed-out',
      'smartTitle':'Smart Connect title','smartDescription':'Smart Connect description','smartButton':'Smart Connect button','smartFootnote':'Smart Connect footnote',
      'connectedTitle':'Connected status title','connectedSubtitle':'Connected status subtitle','connectingTitle':'Connecting status title','connectingSubtitle':'Connecting status subtitle',
      'disconnectingTitle':'Disconnecting status title','disconnectingSubtitle':'Disconnecting status subtitle','failedTitle':'Failed status title','disconnectedTitle':'Disconnected status title','disconnectedSubtitle':'Disconnected status subtitle',
      'pingLabel':'Ping label','myIpLabel':'My IP label','myIpCloudflareLabel':'My IP Cloudflare label','lanIpLabel':'LAN IP label','lanIpCopyTooltip':'LAN IP copy tooltip','lanIpCopied':'LAN IP copied message',
      'pingTesting':'Ping testing text','pingTest':'Ping test button','pingTimeout':'Ping timeout text','connectButton':'Connect button','disconnectButton':'Disconnect button','cancelButton':'Cancel button',
      'loginRequiredTitle':'Login required title','loginRequiredBody':'Login required message','signInButton':'Sign in button','notNowButton':'Not now button',
    },
    'connection': {
      'connectionLabel':'Connection row label','modeLabel':'Mode row label','exitNodeLabel':'Exit Node row label','regionLabel':'Region row label','exitNodeDefault':'Default exit node','exitNodePsiphon':'Psiphon exit node',
      'connectionMasque':'MASQUE option','connectionHttps':'HTTPS option','modeNormal':'Normal mode','exitNodeTor':'Tor exit node','transportTcp':'TCP transport','regionFastest':'Fastest region','modeProxy':'Proxy mode','modeVpn':'VPN mode',
    },
    'account': {
      'accountHint':'Account page description','accountTitle':'Account page title','accountServiceUnavailable':'Account service unavailable','verifiedAccount':'Verified account badge','verificationPending':'Verification pending badge','emailVerificationTitle':'Email verification title','verificationCodeHint':'Verification code hint','resendCode':'Resend code button','backButton':'Back button','welcomeBack':'Welcome back title','resetPassword':'Reset password title','sendRecoveryCode':'Send recovery code button','secureAccess':'Secure access footer','usernameLabel':'Username label','emailLabel':'Email label','passwordLabel':'Password label',
      'changePassword':'Change password button','resendVerification':'Resend verification button','cloudflareVerification':'Cloudflare verification button','signOut':'Sign out button',
      'signIn':'Sign in button','createAccount':'Create account button','verifyEmail':'Verify email button','forgotPassword':'Forgot password link','sendCode':'Send code button','saveButton':'Save button','cancelButton':'Cancel button',
    },
    'settings': {
      'settingsHint':'Settings page description','perAppProxy':'Per-app proxy','tcpFragments':'TCP fragments','scanCleanIps':'Scan clean IPs','scanCleanIpsDescription':'Clean IP scan description','h2TcpFragments':'H2 TCP fragments','h3UdpObfuscation':'H3 UDP obfuscation','scanEndpoints':'Scan endpoints','scanEndpointsMasque':'MASQUE endpoint scan','udpObfuscation':'UDP obfuscation','getBridges':'Get bridges','freshBridges':'Fresh bridges description','dnsServers':'DNS servers','dnsMode':'DNS mode','packetMode':'Packet mode','sourceCodeDescription':'Source code description','linkCopied':'Link copied message','openSourceLicenseDescription':'Open source license description','deleteCustomDomain':'Delete custom domain confirmation','customDomain':'Custom domain','installCertificate':'Install certificate','certificateInstalled':'Certificate installed','installButton':'Install button','warpAccount':'WARP account','renewWarpAccount':'Renew WARP account','masqueAccount':'MASQUE account','renewMasqueAccount':'Renew MASQUE account','typeLabel':'Type label','versionLabel':'Version label','xrayCore':'Xray core label','psiphonCore':'Psiphon core label','torBundle':'Tor bundle label','checkUpdates':'Check updates button','latestRelease':'Latest release description','updateGeoAssets':'Update Geo assets button','latestGeoAssets':'Geo assets description','importSettings':'Import settings button','loadSettingsFromFile':'Load settings description','importSettingsConfirm':'Import settings confirmation','resetSettings':'Reset settings tooltip','resetSettingsConfirmTitle':'Reset confirmation title','resetSettingsConfirmBody':'Reset confirmation message',
      'cancelButton':'Cancel button','resetButton':'Reset button','sourceCode':'Source code item','openSourceLicense':'Open source license item','themeMode':'Theme mode title','themeColor':'Theme color title',
      'systemTheme':'System theme option','lightTheme':'Light theme option','darkTheme':'Dark theme option','saveButton':'Save button',
    },
    'navigation': {
      'workspaceLabel':'Workspace section label','homeLabel':'Home menu item','settingsLabel':'Settings menu item','accountLabel':'Account menu item','adminDashboard':'Admin dashboard tooltip',
      'connectionHistory':'Connection history tooltip','logs':'Logs tooltip','viewConfig':'View config tooltip','openMenu':'Open navigation menu tooltip',
    },
  };
  Map<String, dynamic> _config = {};
  String _section = 'home';
  int _fontSize = 18, _scale = 100;
  Color _accent = const Color(0xFF9B72F2);
  bool _loading = true, _saving = false;
  String? _error;
  DateTime? _updatedAt;

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _title.dispose(); _subtitle.dispose(); _componentText.dispose(); super.dispose(); }

  Map<String, dynamic> _sectionConfig(String key) =>
      Map<String, dynamic>.from(_config[key] as Map? ?? _defaults[key] as Map);

  void _selectSection(String key) {
    final value = _sectionConfig(key);
    setState(() {
      _section = key;
      _title.text = (value['title'] ?? '').toString();
      _subtitle.text = (value['subtitle'] ?? '').toString();
      _fontSize = (value['fontSize'] as num?)?.round() ?? 18;
      _scale = (value['scale'] as num?)?.round() ?? 100;
      _accent = _parseColor(value['accent']);
      final keys = _textFields[key]!.keys.toList();
      _textKey = keys.first;
      final texts = value['texts'] is Map ? Map<String, dynamic>.from(value['texts'] as Map) : <String, dynamic>{};
      _componentText.text = (texts[_textKey] ?? _defaultText(_textKey)).toString();
    });
  }

  Color _parseColor(dynamic value) {
    final raw = value?.toString().replaceFirst('#', '') ?? '9B72F2';
    final parsed = int.tryParse(raw, radix: 16) ?? 0xFF9B72F2;
    return Color(raw.length == 6 ? 0xFF000000 | parsed : parsed);
  }

  String _hex(Color color) => '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}';
  String _defaultText(String key) => const {
    'connectedUsersTitle':'Connected Users','connectedUsersSubtitle':'Currently using VOIDCORE VPN','connectedUsersLoading':'Checking live status…','connectedUsersSignedOut':'Sign in to view live count',
    'smartTitle':'VOIDCORE Smart Connect','smartDescription':'Test the available VOIDCORE connection methods, compare their real tunnel performance, and reconnect using the best result.','smartButton':'Smart Connect','smartFootnote':'VOIDCORE tests each available connection method using a real tunnel, then selects the best measured result.',
    'connectedTitle':'CONNECTED','connectedSubtitle':'Tap to disconnect','connectingTitle':'CONNECTING','connectingSubtitle':'Starting the tunnel…','disconnectingTitle':'DISCONNECTING','disconnectingSubtitle':'Stopping the tunnel…','failedTitle':'CONNECTION FAILED','disconnectedTitle':'DISCONNECTED','disconnectedSubtitle':'Tap to connect',
    'pingLabel':'Ping','myIpLabel':'My IP','myIpCloudflareLabel':'My IP Cloudflare','lanIpLabel':'LAN IP','lanIpCopyTooltip':'Tap to copy','lanIpCopied':'Copied','pingTesting':'Testing','pingTest':'Test','pingTimeout':'Timeout','connectButton':'Connect','disconnectButton':'Disconnect','cancelButton':'Cancel','loginRequiredTitle':'LOGIN REQUIRED','loginRequiredBody':'Sign in to continue using your VOIDCORE account.','signInButton':'SIGN IN','notNowButton':'NOT NOW',
    'connectionLabel':'Connection','modeLabel':'Mode','exitNodeLabel':'Exit Node','regionLabel':'Region','exitNodeDefault':'Default','exitNodePsiphon':'Psiphon','connectionMasque':'MASQUE','connectionHttps':'HTTPS','modeNormal':'Normal','exitNodeTor':'Tor','transportTcp':'TCP','regionFastest':'Fastest','modeProxy':'Proxy mode','modeVpn':'VPN mode',
    'accountHint':'Manage your VOIDCORE ID','accountTitle':'Account Settings','accountServiceUnavailable':'Account service is not configured in this build.','verifiedAccount':'VERIFIED ACCOUNT','verificationPending':'EMAIL VERIFICATION PENDING','emailVerificationTitle':'Verify your email','verificationCodeHint':'Enter the 6-digit security code sent to your email.','resendCode':'Resend code','backButton':'Back','welcomeBack':'Welcome back','resetPassword':'Reset your password','sendRecoveryCode':'Send recovery code','secureAccess':'SECURE ACCESS · VOIDCORE ID','usernameLabel':'Username','emailLabel':'Email address','passwordLabel':'Password','changePassword':'Change password','resendVerification':'Resend verification email','cloudflareVerification':'Cloudflare Verification','signOut':'Sign Out','signIn':'Sign in','createAccount':'Create account','verifyEmail':'Verify email','forgotPassword':'Forgot password?','sendCode':'Send sign-in code','saveButton':'Save','cancelButton':'Cancel',
    'settingsHint':'Configure your experience','perAppProxy':'Per-app proxy','tcpFragments':'TCP Fragments','scanCleanIps':'Scan clean IPs','scanCleanIpsDescription':'Find fast IPs for VLESS','h2TcpFragments':'H2 TCP Fragments','h3UdpObfuscation':'H3 UDP Obfuscation','scanEndpoints':'Scan endpoints','scanEndpointsMasque':'Find fast IPs for MASQUE','udpObfuscation':'UDP Obfuscation','getBridges':'Get bridges','freshBridges':'Fresh bridges from Tor','dnsServers':'DNS servers','dnsMode':'DNS mode','packetMode':'Packet mode','sourceCodeDescription':'View the source code','linkCopied':'Link copied','openSourceLicenseDescription':'GNU GPL v3.0','deleteCustomDomain':'Delete custom domain?','customDomain':'Custom domain','installCertificate':'Install voidcore-cert','certificateInstalled':'voidcore-cert','installButton':'Install','warpAccount':'WARP account','renewWarpAccount':'Renew WARP account','masqueAccount':'MASQUE account','renewMasqueAccount':'Renew MASQUE account','typeLabel':'Type','versionLabel':'Version','xrayCore':'Xray core · Mod','psiphonCore':'Psiphon tunnel core · Mod','torBundle':'Tor Expert Bundle','checkUpdates':'Check for updates','latestRelease':'Latest release on GitHub','updateGeoAssets':'Update Geo assets','latestGeoAssets':'Latest Chocolate4U assets','importSettings':'Import settings','loadSettingsFromFile':'Load settings from a file','importSettingsConfirm':'Import settings?','resetSettings':'Reset settings','resetSettingsConfirmTitle':'Reset settings?','resetSettingsConfirmBody':'Restore all settings to their defaults?','resetButton':'Reset','sourceCode':'Source code','openSourceLicense':'Open Source License','themeMode':'Theme mode','themeColor':'Theme color','systemTheme':'System','lightTheme':'Light','darkTheme':'Dark',
    'workspaceLabel':'WORKSPACES','homeLabel':'Home','settingsLabel':'Settings','accountLabel':'Account','adminDashboard':'Admin Dashboard','connectionHistory':'Connection history','logs':'Logs','viewConfig':'View config','openMenu':'Open navigation menu'
  }[key] ?? key;

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final result = await _auth.adminAppearanceRequest({'action': 'get'});
      final config = Map<String, dynamic>.from(result['config'] as Map? ?? {});
      if (!mounted) return;
      setState(() {
        _config = config;
        _updatedAt = DateTime.tryParse((result['updated_at'] ?? '').toString())?.toLocal();
        _loading = false;
      });
      _selectSection(_section);
    } catch (e) {
      if (mounted) setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _loading = false; });
    }
  }

  void _captureSection() {
    _config[_section] = {
      'title': _title.text.trim(),
      'subtitle': _subtitle.text.trim(),
      'fontSize': _fontSize,
      'scale': _scale,
      'accent': _hex(_accent),
      'texts': {...(_config[_section] is Map && (_config[_section] as Map)['texts'] is Map ? Map<String, dynamic>.from((_config[_section] as Map)['texts'] as Map) : <String, dynamic>{}), _textKey: _componentText.text.trim()},
    };
  }

  Future<void> _save() async {
    _captureSection();
    setState(() { _saving = true; _error = null; });
    try {
      final result = await _auth.adminAppearanceRequest({'action': 'update', 'config': _config});
      if (!mounted) return;
      setState(() {
        _saving = false;
        _updatedAt = DateTime.tryParse((result['updated_at'] ?? '').toString())?.toLocal();
      });
      await AppScope.read(context).refreshSharedAppearance();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Global appearance settings saved and applied.')));
    } catch (e) {
      if (mounted) setState(() { _saving = false; _error = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  Future<void> _reset() async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Reset to Default?'),
      content: const Text('This restores every VOIDCORE section to its default appearance for all users.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reset to Default')),
      ],
    ));
    if (ok != true) return;
    setState(() { _saving = true; _error = null; });
    try {
      final result = await _auth.adminAppearanceRequest({'action': 'reset'});
      final config = Map<String, dynamic>.from(result['config'] as Map? ?? _defaults);
      if (!mounted) return;
      setState(() {
        _config = config;
        _saving = false;
        _updatedAt = DateTime.tryParse((result['updated_at'] ?? '').toString())?.toLocal();
      });
      _selectSection(_section);
      await AppScope.read(context).refreshSharedAppearance();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Appearance restored to defaults for all users.')));
    } catch (e) {
      if (mounted) setState(() { _saving = false; _error = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null && _config.isEmpty) return Center(child: Padding(
      padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.palette_outlined, size: 42), const SizedBox(height: 12),
        Text(_error!, textAlign: TextAlign.center), const SizedBox(height: 12),
        FilledButton.icon(onPressed: _load, icon: const Icon(Symbols.refresh_rounded), label: const Text('Try again')),
      ]),
    ));
    return ListView(padding: const EdgeInsets.all(16), children: [
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [
        CircleAvatar(backgroundColor: theme.colorScheme.primaryContainer, child: Icon(Symbols.palette_rounded, color: theme.colorScheme.primary)),
        const SizedBox(width: 12), const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('APPEARANCE STUDIO', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1)),
          Text('Changes are shared with all users'),
        ])),
        IconButton(tooltip: 'Refresh', onPressed: _saving ? null : _load, icon: const Icon(Symbols.refresh_rounded)),
      ]))),
      const SizedBox(height: 12),
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('APP SECTION', style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: _section,
          decoration: const InputDecoration(border: OutlineInputBorder()),
          items: const [
            DropdownMenuItem(value: 'home', child: Text('Home Page')),
            DropdownMenuItem(value: 'connection', child: Text('Connection Page')),
            DropdownMenuItem(value: 'account', child: Text('Account Page')),
            DropdownMenuItem(value: 'settings', child: Text('Settings Page')),
            DropdownMenuItem(value: 'navigation', child: Text('Navigation Menu')),
          ],
          onChanged: _saving ? null : (v) { if (v != null) { _captureSection(); _selectSection(v); } },
        ),
        const SizedBox(height: 16),
        TextField(controller: _title, enabled: !_saving, decoration: const InputDecoration(labelText: 'Title', prefixIcon: Icon(Symbols.title_rounded))),
        const SizedBox(height: 12),
        TextField(controller: _subtitle, enabled: !_saving, maxLines: 2, decoration: const InputDecoration(labelText: 'Subtitle / Description', prefixIcon: Icon(Symbols.notes_rounded))),
        const SizedBox(height: 18),
        Text('SCREEN COMPONENT TEXT', style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: _textKey,
          decoration: const InputDecoration(labelText: 'Choose a visible element', border: OutlineInputBorder()),
          items: [for (final entry in _textFields[_section]!.entries) DropdownMenuItem(value: entry.key, child: Text(entry.value))],
          onChanged: _saving ? null : (value) {
            if (value == null) return;
            final old = _config[_section] is Map && (_config[_section] as Map)['texts'] is Map
                ? Map<String, dynamic>.from((_config[_section] as Map)['texts'] as Map) : <String, dynamic>{};
            setState(() { _textKey = value; _componentText.text = (old[value] ?? _defaultText(value)).toString(); });
          },
        ),
        const SizedBox(height: 10),
        TextField(controller: _componentText, enabled: !_saving, maxLines: 3,
          decoration: const InputDecoration(labelText: 'Actual text shown in the app', border: OutlineInputBorder())),
        const SizedBox(height: 18),
        Text('Font size · $_fontSize px'),
        Slider(value: _fontSize.toDouble(), min: 12, max: 30, divisions: 18, onChanged: _saving ? null : (v) => setState(() => _fontSize = v.round())),
        Text('Component scale · $_scale%'),
        Slider(value: _scale.toDouble(), min: 80, max: 120, divisions: 8, onChanged: _saving ? null : (v) => setState(() => _scale = v.round())),
        const SizedBox(height: 8),
        Text('Accent color', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(spacing: 10, children: [
          for (final entry in const {'Purple': Color(0xFF9B72F2), 'Blue': Color(0xFF548BFF), 'Green': Color(0xFF36B37E), 'Pink': Color(0xFFE36CB6)}.entries)
            ChoiceChip(label: Text(entry.key), selected: _accent == entry.value, onSelected: _saving ? null : (_) => setState(() => _accent = entry.value)),
        ]),
      ]))),
      const SizedBox(height: 12),
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('LIVE PREVIEW', style: theme.textTheme.labelLarge),
        const SizedBox(height: 12),
        Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: _accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(18), border: Border.all(color: _accent.withValues(alpha: .5))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_title.text.isEmpty ? 'VOIDCORE' : _title.text, style: TextStyle(fontSize: _fontSize.toDouble(), fontWeight: FontWeight.w800, color: _accent)),
            const SizedBox(height: 6),
            Text(_subtitle.text, style: TextStyle(fontSize: (_fontSize * .78).clamp(10, 24).toDouble(), color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 12),
            FilledButton(onPressed: null, child: const Text('Preview Button')),
          ]),
        ),
      ]))),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: theme.colorScheme.error))),
      const SizedBox(height: 14),
      FilledButton.icon(onPressed: _saving ? null : _save, icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Symbols.save_rounded), label: Text(_saving ? 'Saving…' : 'Save Changes')),
      const SizedBox(height: 8),
      OutlinedButton.icon(onPressed: _saving ? null : _reset, icon: const Icon(Symbols.settings_backup_restore_rounded), label: const Text('Reset to Default')),
      if (_updatedAt != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text('Last updated: ${_updatedAt!.toString().substring(0, 16)}', textAlign: TextAlign.center, style: theme.textTheme.bodySmall)),
    ]);
  }
}
