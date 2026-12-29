import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../services/voidcore_auth.dart';
import '../services/monetization_service.dart';
import 'app_motion.dart';

class AdminUsersPage extends StatefulWidget {
  final bool showAppBar;
  const AdminUsersPage({super.key, this.showAppBar = true});
  @override
  State<AdminUsersPage> createState() => _AdminUsersPageState();
}

class _AdminUsersPageState extends State<AdminUsersPage> {
  final _auth = VoidcoreAuthService();
  final _money = MonetizationService();
  List<Map<String, dynamic>> _plans = [];
  List<Map<String, dynamic>> _users = [];
  bool _loading = true;
  bool _canGrantPermissions = false;
  String? _error;
  Timer? _presenceRefresh;

  @override
  void initState() {
    super.initState();
    _load();
    _presenceRefresh = Timer.periodic(const Duration(seconds: 5), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _presenceRefresh?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() { _loading = true; _error = null; });
    try {
      final accessResult = await _auth.adminRequest({'action': 'my-access'});
      final ownPermissions = accessResult['permissions'];
      _canGrantPermissions = ownPermissions is Map &&
          (ownPermissions['full_access'] == true);
      final data = await _auth.adminRequest({'action': 'list'});
      var items = (data['users'] as List? ?? [])
          .whereType<Map>().map((v) => Map<String, dynamic>.from(v)).toList();
      if (!silent) {
        final finance = await Future.wait([
          _money.adminList('wallets', query: 'select=user_id,balance'),
          _money.adminList('user_subscriptions', query: 'select=*,subscription_plans(name,tier_key)&status=eq.active&expires_at=gt.${DateTime.now().toUtc().toIso8601String()}&order=expires_at.desc'),
          _money.adminList('subscription_plans', query: 'select=id,name,duration_days,tier_key&order=sort_order.asc'),
        ]);
        final balances = {for (final row in finance[0]) row['user_id'].toString(): row['balance']};
        final activePlans = <String, Map<String, dynamic>>{};
        for (final row in finance[1]) {
          final userId = row['user_id'].toString();
          if (activePlans.containsKey(userId)) continue;
          final plan = row['subscription_plans'] is Map
              ? Map<String, dynamic>.from(row['subscription_plans'])
              : <String, dynamic>{};
          activePlans[userId] = {
            'name': plan['name'] ?? 'Active subscription',
            'expires_at': row['expires_at'],
            'is_unlimited': row['is_unlimited_override'] == true,
          };
        }
        _plans = finance[2];
        items = [for (final user in items) {
          ...user,
          'wallet_balance': balances[user['id'].toString()] ?? 0,
          'active_subscription': activePlans[user['id'].toString()],
        }];
      } else {
        final existing = {for (final u in _users) u['id'].toString(): u};
        items = [for (final user in items) {
          ...user,
          'wallet_balance': existing[user['id'].toString()]?['wallet_balance'] ?? 0,
          'active_subscription': existing[user['id'].toString()]?['active_subscription'],
        }];
      }
      if (mounted) setState(() { _users = items; _loading = false; _error = null; });
    } catch (e) {
      if (mounted && (!silent || _users.isEmpty)) {
        setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _loading = false; });
      }
    }
  }

  Future<void> _action(Map<String, dynamic> user, String action) async {
    final username = (user['username'] ?? 'this account').toString();
    if (action == 'delete') {
      final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Delete account permanently?'),
        content: Text('This permanently deletes $username and its VOIDCORE authentication account. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete account')),
        ],
      ));
      if (ok != true) return;
    }
    try {
      await _auth.adminRequest({'action': action, 'userId': user['id']});
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(action == 'delete' ? 'Account deleted.' : action == 'disable' ? 'Account disabled.' : 'Account enabled.')),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _manageAccess(Map<String, dynamic> user) async {
    final tag = user['tag'] is Map ? Map<String, dynamic>.from(user['tag'] as Map) : <String, dynamic>{};
    final tagName = TextEditingController(text: (tag['name'] ?? '').toString());
    var selectedColor = _parseTagColor(tag['color']?.toString()) ?? const Color(0xFF9B72F2);
    final tagHex = TextEditingController(text: _colorHex(selectedColor));
    var invalidHex = false;
    final current = user['permissions'] is Map
        ? Map<String, dynamic>.from(user['permissions'] as Map)
        : <String, dynamic>{};
    const permissionKeys = ['show_admin_panel', 'manage_accounts', 'manage_services', 'manage_dns', 'manage_tickets', 'manage_store', 'manage_payments'];
    final permissions = <String, bool>{
      for (final key in permissionKeys) key: current[key] == true,
    };
    var fullAccess = current['full_access'] == true;
    if (fullAccess) {
      for (final key in permissionKeys) { permissions[key] = true; }
    }
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: Text('Manage ${(user['username'] ?? 'Account').toString()}'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ACCOUNT TAGS', style: Theme.of(dialogContext).textTheme.labelLarge?.copyWith(letterSpacing: 1)),
                  const SizedBox(height: 10),
                  TextField(
                    controller: tagName,
                    maxLength: 32,
                    onChanged: (_) => refresh(() {}),
                    decoration: const InputDecoration(labelText: 'Tag name', hintText: 'e.g. VIP'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final color = await showDialog<Color>(
                        context: dialogContext,
                        builder: (_) => _FullColorPicker(initialColor: selectedColor),
                      );
                      if (color != null) refresh(() {
                        selectedColor = color;
                        tagHex.text = _colorHex(color);
                        invalidHex = false;
                      });
                    },
                    icon: Icon(Symbols.palette_rounded, color: selectedColor),
                    label: const Text('Choose tag color'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: tagHex,
                    maxLength: 7,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[#0-9A-Fa-f]'))],
                    decoration: InputDecoration(
                      labelText: 'HEX color',
                      hintText: '#9B72F2',
                      counterText: '',
                      errorText: invalidHex ? 'Enter a valid HEX code, e.g. #9B72F2' : null,
                      suffixIcon: IconButton(
                        tooltip: 'Copy HEX code',
                        onPressed: () => Clipboard.setData(ClipboardData(text: tagHex.text.trim().toUpperCase())),
                        icon: const Icon(Symbols.content_copy_rounded),
                      ),
                    ),
                    onChanged: (value) => refresh(() {
                      final parsed = _parseTagColor(value.trim());
                      invalidHex = parsed == null;
                      if (parsed != null) selectedColor = parsed;
                    }),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: selectedColor.withValues(alpha: .14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: selectedColor.withValues(alpha: .65)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            tagName.text.trim().isEmpty ? 'TAG PREVIEW' : tagName.text.trim().toUpperCase(),
                            style: TextStyle(color: selectedColor, fontWeight: FontWeight.w800),
                          ),
                        ),
                        Text(_colorHex(selectedColor), style: TextStyle(color: selectedColor, fontSize: 12)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  if (_canGrantPermissions) ...[
                    Text('ADMIN PERMISSIONS', style: Theme.of(dialogContext).textTheme.labelLarge?.copyWith(letterSpacing: 1)),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Full Access'),
                      subtitle: const Text('Grant every available admin permission.'),
                      value: fullAccess,
                      onChanged: (value) => refresh(() {
                        fullAccess = value;
                        for (final key in permissionKeys) { permissions[key] = value; }
                      }),
                    ),
                    const Divider(),
                    for (final item in const [
                      ('show_admin_panel', 'Show admin panel', 'Allow access to the admin dashboard.'),
                      ('manage_accounts', 'Manage accounts', 'View and manage user accounts.'),
                      ('manage_services', 'Manage services', 'Change VPN service settings.'),
                      ('manage_dns', 'Manage DNS', 'Manage the shared DNS catalog.'),
                      ('manage_tickets', 'Manage Tickets', 'View, reply to and manage support tickets.'),
                      ('manage_store', 'Manage Store', 'Manage subscription plans, VCoin packages and payment methods.'),
                      ('manage_payments', 'Manage Payments', 'Review cash receipts and manage customer orders.'),
                    ])
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(item.$2),
                        subtitle: Text(item.$3),
                        value: permissions[item.$1] ?? false,
                        onChanged: fullAccess ? null : (value) => refresh(() {
                          permissions[item.$1] = value;
                          if (item.$1 == 'show_admin_panel' && !value) {
                            for (final key in permissionKeys) { permissions[key] = false; }
                          } else if (value && item.$1 != 'show_admin_panel') {
                            permissions['show_admin_panel'] = true;
                          }
                        }),
                      ),
                  ] else ...[
                    const SizedBox(height: 18),
                    Text('ADMIN PERMISSIONS', style: Theme.of(dialogContext).textTheme.labelLarge?.copyWith(letterSpacing: 1)),
                    const SizedBox(height: 8),
                    const Text('Only a Full Access administrator can change permissions. You can still update this account tag.'),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                tagName.clear();
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Remove Tag'),
            ),
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(onPressed: invalidHex ? null : () => Navigator.pop(dialogContext, true), child: const Text('Save changes')),
          ],
        ),
      ),
    );
    if (result == true) {
      try {
        await _auth.adminRequest({
          'action': _canGrantPermissions ? 'set-access' : 'set-tag',
          'userId': user['id'],
          'tagName': tagName.text.trim().isEmpty ? null : tagName.text.trim(),
          'tagColor': tagName.text.trim().isEmpty ? null : _colorHex(selectedColor),
          if (_canGrantPermissions) 'permissions': {'full_access': fullAccess, ...permissions},
        });
        await _load();
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Account tag and permissions saved.')),
        );
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
    tagName.dispose();
    tagHex.dispose();
  }

  Color? _parseTagColor(String? value) {
    if (value == null || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value)) return null;
    return Color(int.parse(value.substring(1), radix: 16) | 0xFF000000);
  }

  String _colorHex(Color color) =>
      '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

  Future<void> _adjustWallet(Map<String, dynamic> user) async {
    final amount = TextEditingController();
    final reason = TextEditingController(text: 'Administrator wallet adjustment');
    final result = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text('Adjust VCoins · ${user['username']}'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Current balance: ${user['wallet_balance'] ?? 0} VCoins'),
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(signed: true),
          decoration: const InputDecoration(labelText: 'Amount (+ or -)')),
        TextField(controller: reason, decoration: const InputDecoration(labelText: 'Reason')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apply'))],
    ));
    if (result != true) return;
    final value = int.tryParse(amount.text.trim());
    if (value == null || value == 0 || reason.text.trim().isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a non-zero amount and reason.')));
      return;
    }
    try {
      await _money.adminAdjustVcoins(userId: user['id'].toString(), amount: value, description: reason.text.trim());
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Wallet updated.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
  }

  Future<void> _grantSubscription(Map<String, dynamic> user) async {
    if (_plans.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Create a subscription plan in Store first.')));
      return;
    }
    String? selected = _plans.first['id']?.toString();
    final days = TextEditingController(text: '${_plans.first['duration_days'] ?? 30}');
    bool unlimited = false;
    final result = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, refresh) => AlertDialog(
      title: Text('Grant subscription · ${user['username']}'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(
          value: selected,
          decoration: const InputDecoration(labelText: 'Plan'),
          items: [for (final plan in _plans) DropdownMenuItem(value: plan['id'].toString(), child: Text((plan['name'] ?? 'Plan').toString()))],
          onChanged: (value) => refresh(() {
            selected = value;
            final plan = _plans.firstWhere((p) => p['id'].toString() == value);
            days.text = '${plan['duration_days'] ?? 30}';
          }),
        ),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Unlimited subscription'), subtitle: const Text('Remove the daily data quota for this user only.'), value: unlimited, onChanged: (value) => refresh(() => unlimited = value)),
        TextField(controller: days, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Duration in days')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Activate'))],
    )));
    if (result != true || selected == null) return;
    final duration = int.tryParse(days.text.trim());
    if (duration == null || duration < 1 || duration > 3650) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Duration must be between 1 and 3650 days.')));
      return;
    }
    try {
      await _money.adminGrantSubscription(userId: user['id'].toString(), planId: selected!, durationDays: duration, unlimited: unlimited);
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Subscription activated.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
  }

  Future<void> _edit(Map<String, dynamic> user) async {
    final username = TextEditingController(text: (user['username'] ?? '').toString());
    final email = TextEditingController(text: (user['email'] ?? '').toString());
    final password = TextEditingController();
    final form = GlobalKey<FormState>();
    final result = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Edit account'),
      content: Form(key: form, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(controller: username, decoration: const InputDecoration(labelText: 'Username'),
          validator: (v) => RegExp(r'^[A-Za-z0-9_]{3,24}$').hasMatch((v ?? '').trim()) ? null : 'Use 3–24 letters, numbers or underscores.'),
        const SizedBox(height: 12),
        TextFormField(controller: email, keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Email address'),
          validator: (v) => (v ?? '').contains('@') ? null : 'Enter a valid email.'),
        const SizedBox(height: 12),
        TextFormField(controller: password, obscureText: true,
          decoration: const InputDecoration(labelText: 'New password (optional)'),
          validator: (v) => (v == null || v.isEmpty || v.length >= 8) ? null : 'Use at least 8 characters.'),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () { if (form.currentState!.validate()) Navigator.pop(ctx, true); }, child: const Text('Save')),
      ],
    ));
    if (result != true) { username.dispose(); email.dispose(); password.dispose(); return; }
    try {
      await _auth.adminRequest({
        'action': 'update', 'userId': user['id'],
        'username': username.text.trim(), 'email': email.text.trim(),
        if (password.text.isNotEmpty) 'password': password.text,
      });
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Account updated. A changed email may require confirmation.')),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally { username.dispose(); email.dispose(); password.dispose(); }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: widget.showAppBar ? AppBar(
        title: const Text('Accounts'),
        actions: [IconButton(tooltip: 'Refresh accounts', onPressed: _loading ? null : _load, icon: const Icon(Symbols.refresh_rounded))],
      ) : null,
      body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Symbols.admin_panel_settings_rounded, size: 44),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Try again')),
            ])))
          : RefreshIndicator(onRefresh: _load, child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('USER DIRECTORY', style: theme.textTheme.labelLarge?.copyWith(letterSpacing: 1.2)),
                const SizedBox(height: 6),
                Text('${_users.length} accounts · ${_users.where((u) => u['online'] == true).length} online', style: theme.textTheme.bodySmall),
                const SizedBox(height: 14),
                for (var index = 0; index < _users.length; index++)
                  AppStaggeredEntrance(
                    key: ValueKey('admin-user-${_users[index]['id']}'),
                    index: index,
                    child: _userCard(_users[index], theme),
                  ),
                if (_users.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Text('No accounts found.', textAlign: TextAlign.center)),
              ],
            )),
    );
  }

  Widget _userCard(Map<String, dynamic> user, ThemeData theme) {
    final isAdmin = user['role'] == 'admin';
    final disabled = user['disabled'] == true;
    final username = (user['username'] ?? 'Unknown').toString();
    final email = (user['email'] ?? 'No email').toString();
    final verified = user['email_confirmed_at'] != null;
    final online = user['online'] == true;
    final appVersion = (user['app_version'] ?? '—').toString().split('+').first.trim();
    final tag = user['tag'] is Map ? Map<String, dynamic>.from(user['tag'] as Map) : <String, dynamic>{};
    final tagColor = _parseTagColor(tag['color']?.toString());
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: isAdmin ? null : () => _manageAccess(user),
        child: Padding(padding: const EdgeInsets.all(16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            CircleAvatar(child: Icon(isAdmin ? Symbols.admin_panel_settings_rounded : Symbols.person_rounded)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(username, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              Text(email, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
              Text(appVersion.isEmpty ? '—' : appVersion, style: theme.textTheme.bodySmall),
              Text('${user['wallet_balance'] ?? 0} VCoins', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
              if (user['active_subscription'] is Map)
                Text('${(user['active_subscription'] as Map)['name']}${(user['active_subscription'] as Map)['is_unlimited'] == true ? ' · UNLIMITED' : ''} · active', style: theme.textTheme.bodySmall?.copyWith(color: Colors.green)),

            ])),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (tag['name'] != null && tagColor != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: tagColor.withValues(alpha: .14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      tag['name'].toString().toUpperCase(),
                      style: TextStyle(color: tagColor, fontSize: 10, fontWeight: FontWeight.w800),
                    ),
                  ),
                if (isAdmin) const Chip(label: Text('ADMIN'))
                else Chip(label: Text(disabled ? 'DISABLED' : 'ACTIVE')),
              ],
            ),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            _status(online ? '● ONLINE' : '● OFFLINE', online ? Colors.green : Colors.grey),
            _status(verified ? 'EMAIL VERIFIED' : 'UNVERIFIED', verified ? Colors.green : Colors.orange),
            if (isAdmin) _status('PROTECTED ADMIN', theme.colorScheme.primary),
          ]),
          if (!isAdmin) ...[
            const Divider(height: 20),
            Wrap(alignment: WrapAlignment.end, spacing: 6, runSpacing: 4, children: [
              TextButton.icon(onPressed: () => _edit(user), icon: const Icon(Symbols.edit_rounded), label: const Text('Edit')),
              TextButton.icon(onPressed: () => _adjustWallet(user), icon: const Icon(Symbols.toll_rounded), label: const Text('VCoin')),
              TextButton.icon(onPressed: () => _grantSubscription(user), icon: const Icon(Symbols.workspace_premium_rounded), label: const Text('Grant plan')),
              TextButton.icon(onPressed: () => _action(user, disabled ? 'enable' : 'disable'),
                icon: Icon(disabled ? Symbols.lock_open_rounded : Symbols.block_rounded),
                label: Text(disabled ? 'Enable' : 'Disable')),
              TextButton.icon(onPressed: () => _action(user, 'delete'),
                icon: const Icon(Symbols.delete_outline_rounded), label: const Text('Delete'),
                style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error)),
            ]),
          ],
        ],
      )),
      ),
    );
  }

  Widget _status(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
    child: Text(text, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w800)),
  );
}

class _FullColorPicker extends StatefulWidget {
  final Color initialColor;
  const _FullColorPicker({required this.initialColor});

  @override
  State<_FullColorPicker> createState() => _FullColorPickerState();
}

class _FullColorPickerState extends State<_FullColorPicker> {
  late HSVColor _color;

  @override
  void initState() {
    super.initState();
    _color = HSVColor.fromColor(widget.initialColor);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Choose tag color'),
          leading: IconButton(
            tooltip: 'Close',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded),
          ),
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Pick any shade from the full color spectrum.',
                  style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 14),
                Expanded(
                  child: LayoutBuilder(builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    final height = constraints.maxHeight;
                    return GestureDetector(
                      onPanDown: (details) => _pick(details.localPosition, Size(width, height)),
                      onPanUpdate: (details) => _pick(details.localPosition, Size(width, height)),
                      child: CustomPaint(
                        size: Size(width, height),
                        painter: _SaturationValuePainter(_color.hue),
                        child: Stack(children: [
                          Positioned(
                            left: (_color.saturation * (width - 20)).clamp(0.0, width - 20).toDouble(),
                            top: ((1 - _color.value) * (height - 20)).clamp(0.0, height - 20).toDouble(),
                            child: Container(
                              width: 20, height: 20,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 2),
                                boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 4)],
                              ),
                            ),
                          ),
                        ]),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 18),
                Container(
                  height: 14,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    gradient: const LinearGradient(colors: [
                      Color(0xFFFF0000), Color(0xFFFFFF00), Color(0xFF00FF00),
                      Color(0xFF00FFFF), Color(0xFF0000FF), Color(0xFFFF00FF),
                      Color(0xFFFF0000),
                    ]),
                  ),
                ),
                Row(children: [
                  const Text('Hue'),
                  Expanded(
                    child: Slider(
                      min: 0,
                      max: 360,
                      value: _color.hue.clamp(0.0, 360.0).toDouble(),
                      activeColor: _color.toColor(),
                      onChanged: (value) => setState(() => _color = _color.withHue(value)),
                    ),
                  ),
                ]),
                Container(
                  height: 46,
                  decoration: BoxDecoration(
                    color: _color.toColor(),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                const SizedBox(height: 8),
                Center(
                  child: Text(
                    '#${_color.toColor().toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.all(16),
          child: Row(children: [
            Expanded(child: OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            )),
            const SizedBox(width: 12),
            Expanded(child: FilledButton(
              onPressed: () => Navigator.pop(context, _color.toColor()),
              child: const Text('Select color'),
            )),
          ]),
        ),
      ),
    );
  }

  void _pick(Offset point, Size size) {
    setState(() => _color = _color
        .withSaturation((point.dx / size.width).clamp(0.0, 1.0).toDouble())
        .withValue((1 - point.dy / size.height).clamp(0.0, 1.0).toDouble()));
  }
}

class _SaturationValuePainter extends CustomPainter {
  final double hue;
  const _SaturationValuePainter(this.hue);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final base = HSVColor.fromAHSV(1, hue, 1, 1).toColor();
    canvas.drawRect(rect, Paint()..color = base);
    canvas.drawRect(rect, Paint()..shader = const LinearGradient(
      colors: [Colors.white, Colors.transparent],
    ).createShader(rect));
    canvas.drawRect(rect, Paint()..shader = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Colors.transparent, Colors.black],
    ).createShader(rect));
  }

  @override
  bool shouldRepaint(covariant _SaturationValuePainter oldDelegate) => oldDelegate.hue != hue;
}
