import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/voidcore_auth.dart';

class AdminServicesPage extends StatefulWidget {
  const AdminServicesPage({super.key});

  @override
  State<AdminServicesPage> createState() => _AdminServicesPageState();
}

class _AdminServicesPageState extends State<AdminServicesPage> {
  final _auth = VoidcoreAuthService();
  final _message = TextEditingController();
  final _manualCount = TextEditingController(text: '0');
  bool _enabled = true;
  bool _maintenance = false;
  bool _forceUpdateEnabled = true;
  bool _randomizedConnectedUsers = false;
  bool _manualConnectedUsers = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  DateTime? _updatedAt;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _load();
    _refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted && !_saving && !FocusScope.of(context).hasFocus) {
        _load(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _message.dispose();
    _manualCount.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() { _loading = true; _error = null; });
    try {
      final result = await _auth.adminServicesRequest({'action': 'get'});
      final service = Map<String, dynamic>.from(result['service'] as Map? ?? {});
      if (!mounted) return;
      setState(() {
        _enabled = service['enabled'] != false;
        _maintenance = service['maintenance'] == true;
        _forceUpdateEnabled = service['force_update_enabled'] != false;
        _randomizedConnectedUsers = service['randomized_connected_users'] == true;
        _manualConnectedUsers = service['manual_connected_users'] == true;
        _manualCount.text = ((service['manual_connected_users_count'] as num?)?.toInt() ?? 0).toString();
        _message.text = (service['message'] ?? '').toString();
        _updatedAt = DateTime.tryParse((service['updated_at'] ?? '').toString())?.toLocal();
        _loading = false;
      });
    } catch (error) {
      if (mounted) setState(() { _error = error.toString().replaceFirst('Exception: ', ''); _loading = false; });
    }
  }

  Future<void> _save() async {
    setState(() { _saving = true; _error = null; });
    try {
      final result = await _auth.adminServicesRequest({
        'action': 'update',
        'enabled': _enabled,
        'maintenance': _maintenance,
        'force_update_enabled': _forceUpdateEnabled,
        'randomized_connected_users': _randomizedConnectedUsers,
        'manual_connected_users': _manualConnectedUsers,
        'manual_connected_users_count': int.tryParse(_manualCount.text.trim()) ?? 0,
        'message': _message.text.trim(),
      });
      final service = Map<String, dynamic>.from(result['service'] as Map? ?? {});
      if (!mounted) return;
      setState(() {
        _updatedAt = DateTime.tryParse((service['updated_at'] ?? '').toString())?.toLocal();
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('VPN service settings saved.')),
      );
    } catch (error) {
      if (mounted) setState(() { _error = error.toString().replaceFirst('Exception: ', ''); _saving = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null && _updatedAt == null) {
      return Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Symbols.cloud_off_rounded, size: 42),
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: _load, icon: const Icon(Symbols.refresh_rounded), label: const Text('Try again')),
        ]),
      ));
    }
    final unavailable = !_enabled || _maintenance;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(children: [
              CircleAvatar(
                radius: 25,
                backgroundColor: (unavailable ? theme.colorScheme.error : Colors.green).withValues(alpha: .12),
                child: Icon(unavailable ? Symbols.power_off_rounded : Symbols.shield_rounded,
                  color: unavailable ? theme.colorScheme.error : Colors.green),
              ),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('VPN SERVICE', style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 1.1)),
                const SizedBox(height: 4),
                Text(_maintenance ? 'Maintenance mode' : _enabled ? 'Service enabled' : 'Service disabled',
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              ])),
              IconButton(tooltip: 'Refresh', onPressed: _saving ? null : _load, icon: const Icon(Symbols.refresh_rounded)),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(children: [
            SwitchListTile(
              secondary: const Icon(Symbols.power_settings_new_rounded),
              title: const Text('Enable VPN service'),
              subtitle: const Text('Allow users to start new VPN connections.'),
              value: _enabled,
              onChanged: _saving ? null : (value) => setState(() => _enabled = value),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            SwitchListTile(
              secondary: const Icon(Symbols.system_update_alt_rounded),
              title: const Text('Force update'),
              subtitle: const Text('Require users to install the latest release before opening the app.'),
              value: _forceUpdateEnabled,
              onChanged: _saving ? null : (value) => setState(() => _forceUpdateEnabled = value),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            SwitchListTile(
              secondary: const Icon(Symbols.construction_rounded),
              title: const Text('Maintenance mode'),
              subtitle: const Text('Show a maintenance notice and block new connections.'),
              value: _maintenance,
              onChanged: _saving ? null : (value) => setState(() => _maintenance = value),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(children: [
            SwitchListTile(
              secondary: const Icon(Symbols.groups_rounded),
              title: const Text('Randomized Connected Users'),
              subtitle: const Text('Show a clearly labeled estimate that changes every 2 seconds based on Iran local time. Real VPN connections are never changed.'),
              value: _randomizedConnectedUsers,
              onChanged: _saving ? null : (value) => setState(() => _randomizedConnectedUsers = value),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            SwitchListTile(
              secondary: const Icon(Symbols.tune_rounded),
              title: const Text('Manual Connected Users'),
              subtitle: const Text('Add a fixed manual estimate to the real online count. It is shown separately from real connections.'),
              value: _manualConnectedUsers,
              onChanged: _saving ? null : (value) => setState(() => _manualConnectedUsers = value),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: TextField(
                controller: _manualCount,
                enabled: !_saving && _manualConnectedUsers,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Manual estimated users',
                  hintText: '0',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Text(
                'The home screen labels this as an estimate and displays the real online count separately.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('USER NOTICE', style: theme.textTheme.labelLarge?.copyWith(letterSpacing: 1)),
              const SizedBox(height: 8),
              TextField(
                controller: _message,
                minLines: 3,
                maxLines: 5,
                maxLength: 500,
                enabled: !_saving,
                decoration: const InputDecoration(
                  hintText: 'Enter a message shown when the VPN service is unavailable.',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 4),
              Text('This message is stored centrally and can be changed by an administrator.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ]),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _saving ? null : _save,
          icon: _saving
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Symbols.save_rounded),
          label: Text(_saving ? 'Saving…' : 'Save service settings'),
        ),
        if (_updatedAt != null) ...[
          const SizedBox(height: 10),
          Text('Last updated: ${_updatedAt!.toString().substring(0, 16)}',
            textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
        ],
      ],
    );
  }
}
