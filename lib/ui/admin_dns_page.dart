import 'dart:io';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/voidcore_auth.dart';

class AdminDnsPage extends StatefulWidget {
  const AdminDnsPage({super.key});

  @override
  State<AdminDnsPage> createState() => _AdminDnsPageState();
}

class _AdminDnsPageState extends State<AdminDnsPage> {
  final _auth = VoidcoreAuthService();
  List<Map<String, dynamic>> _providers = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final result = await _auth.adminDnsCatalogRequest({'action': 'admin-get'});
      if (!mounted) return;
      setState(() {
        _providers = (result['providers'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _loading = false;
      });
    } catch (error) {
      if (mounted) setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _editProvider([Map<String, dynamic>? existing]) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _DnsProviderEditor(provider: existing),
    );
    if (result == null) return;
    setState(() => _saving = true);
    try {
      await _auth.adminDnsCatalogRequest({'action': 'upsert', 'provider': result});
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('DNS provider saved.')),
      );
    } catch (error) {
      if (mounted) {
        setState(() { _saving = false; _error = error.toString().replaceFirst('Exception: ', ''); });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteProvider(Map<String, dynamic> provider) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete DNS provider?'),
        content: Text('Remove ${provider['name']} from the DNS Changer catalog?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton.tonal(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _saving = true);
    try {
      await _auth.adminDnsCatalogRequest({'action': 'delete', 'id': provider['id']});
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null && _providers.isEmpty) {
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
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              const CircleAvatar(child: Icon(Symbols.dns_rounded)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('DNS PROVIDERS', style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 1.1)),
                const SizedBox(height: 3),
                Text('${_providers.length} providers', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              ])),
              IconButton(tooltip: 'Refresh', onPressed: _saving ? null : _load, icon: const Icon(Symbols.refresh_rounded)),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        if (_error != null) ...[
          Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          const SizedBox(height: 8),
        ],
        for (final provider in _providers)
          Card(
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Symbols.dns_rounded)),
              title: Text((provider['name'] ?? '').toString()),
              subtitle: Text([
                (provider['description'] ?? '').toString(),
                (provider['ips'] as List? ?? const []).join(' · '),
              ].where((value) => value.isNotEmpty).join('\n')),
              isThreeLine: true,
              trailing: PopupMenuButton<String>(
                enabled: !_saving,
                onSelected: (value) {
                  if (value == 'edit') _editProvider(provider);
                  if (value == 'delete') _deleteProvider(provider);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _saving ? null : () => _editProvider(),
          icon: const Icon(Symbols.add_rounded),
          label: const Text('Add DNS provider'),
        ),
        const SizedBox(height: 8),
        Text('Changes are published to the DNS Changer catalog for all app users.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }
}

class _DnsProviderEditor extends StatefulWidget {
  final Map<String, dynamic>? provider;
  const _DnsProviderEditor({this.provider});

  @override
  State<_DnsProviderEditor> createState() => _DnsProviderEditorState();
}

class _DnsProviderEditorState extends State<_DnsProviderEditor> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _primary;
  late final TextEditingController _secondary;
  late final TextEditingController _host;
  String? _error;
  late bool _udp;
  late bool _tcp;
  late bool _doh;
  late bool _doq;

  @override
  void initState() {
    super.initState();
    final provider = widget.provider;
    _udp = provider?['udp'] != false;
    _tcp = provider?['tcp'] != false;
    _doh = provider?['doh'] == true;
    _doq = provider?['doq'] == true;
    final ips = (provider?['ips'] as List? ?? const []).map((e) => e.toString()).toList();
    _name = TextEditingController(text: (provider?['name'] ?? '').toString());
    _description = TextEditingController(text: (provider?['description'] ?? '').toString());
    _primary = TextEditingController(text: ips.isNotEmpty ? ips[0] : '');
    _secondary = TextEditingController(text: ips.length > 1 ? ips[1] : '');
    _host = TextEditingController(text: (provider?['host'] ?? '').toString());
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _primary.dispose();
    _secondary.dispose();
    _host.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final primary = _primary.text.trim();
    final secondary = _secondary.text.trim();
    final host = _host.text.trim();
    if (name.isEmpty || name.length > 60) {
      setState(() => _error = 'Enter a DNS name (maximum 60 characters).');
      return;
    }
    if (InternetAddress.tryParse(primary) == null ||
        (secondary.isNotEmpty && InternetAddress.tryParse(secondary) == null)) {
      setState(() => _error = 'Enter valid Primary and Secondary IP addresses.');
      return;
    }
    if (host.isNotEmpty && !RegExp(r'^[a-zA-Z0-9.-]+$').hasMatch(host) &&
        InternetAddress.tryParse(host) == null) {
      setState(() => _error = 'Enter a valid DNS hostname or IP address.');
      return;
    }
    if (!_udp && !_tcp && !_doh && !_doq) {
      setState(() => _error = 'Select at least one DNS protocol.');
      return;
    }
    if ((_doh || _doq) && (host.isEmpty || InternetAddress.tryParse(host) != null)) {
      setState(() => _error = 'DoH and DoQ require a hostname, not an IP address.');
      return;
    }
    final id = (widget.provider?['id'] ?? name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]+'), '-'))
        .toString().replaceAll(RegExp(r'^-+|-+$'), '');
    if (id.length < 2 || id.length > 60) {
      setState(() => _error = 'DNS name must produce a valid unique ID.');
      return;
    }
    Navigator.pop(context, {
      'id': id,
      'name': name,
      'description': _description.text.trim(),
      'host': host.isEmpty ? primary : host,
      'path': (widget.provider?['path'] ?? '/dns-query').toString(),
      'ips': [primary, if (secondary.isNotEmpty) secondary],
      'bootstraps': [primary, if (secondary.isNotEmpty) secondary],
      'udp': _udp,
      'tcp': _tcp,
      'doh': _doh,
      'doq': _doq,
      'display_order': widget.provider?['display_order'] ?? 100,
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.provider == null ? 'Add DNS provider' : 'Edit DNS provider'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'DNS name', hintText: 'e.g. Cloudflare')),
          const SizedBox(height: 12),
          TextField(controller: _description, decoration: const InputDecoration(labelText: 'Description')),
          const SizedBox(height: 12),
          TextField(controller: _primary, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Primary DNS IP', hintText: '1.1.1.1')),
          const SizedBox(height: 12),
          TextField(controller: _secondary, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Secondary DNS IP', hintText: '1.0.0.1')),
          const SizedBox(height: 12),
          TextField(controller: _host, decoration: const InputDecoration(labelText: 'Hostname (optional)', hintText: 'dns.example.com')),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerLeft, child: Text('Supported protocols', style: Theme.of(context).textTheme.labelLarge)),
          SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('UDP'), value: _udp, onChanged: (value) => setState(() => _udp = value)),
          SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('TCP'), value: _tcp, onChanged: (value) => setState(() => _tcp = value)),
          SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('DNS over HTTPS (DoH)'), value: _doh, onChanged: (value) => setState(() => _doh = value)),
          SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('DNS over QUIC (DoQ)'), value: _doq, onChanged: (value) => setState(() => _doq = value)),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('Save DNS')),
      ],
    );
  }
}
).hasMatch(host) &&
        InternetAddress.tryParse(host) == null) {
      setState(() => _error = 'Enter a valid DNS hostname.');
      return;
    }
    if (!_udp && !_tcp && !_doh && !_doq) {
      setState(() => _error = 'Select at least one DNS protocol.');
      return;
    }
    if ((_doh || _doq) && (host.isEmpty || InternetAddress.tryParse(host) != null)) {
      setState(() => _error = 'DoH and DoQ require a hostname, not an IP address.');
      return;
    }
    final id = (widget.provider?['id'] ?? name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]+'), '-'))
        .toString().replaceAll(RegExp(r'^-+|-+$'), '');
    if (id.length < 2 || id.length > 60) {
      setState(() => _error = 'DNS name must produce a valid unique ID.');
      return;
    }
    Navigator.pop(context, {
      'id': id,
      'name': name,
      'description': _description.text.trim(),
      'host': host.isEmpty ? primary : host,
      'path': (widget.provider?['path'] ?? '/dns-query').toString(),
      'ips': [primary, if (secondary.isNotEmpty) secondary],
      'bootstraps': [primary, if (secondary.isNotEmpty) secondary],
      'udp': true,
      'tcp': true,
      'doh': false,
      'doq': false,
      'display_order': widget.provider?['display_order'] ?? 100,
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.provider == null ? 'Add DNS provider' : 'Edit DNS provider'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'DNS name', hintText: 'e.g. Cloudflare')),
          const SizedBox(height: 12),
          TextField(controller: _description, decoration: const InputDecoration(labelText: 'Description')),
          const SizedBox(height: 12),
          TextField(controller: _primary, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Primary DNS IP', hintText: '1.1.1.1')),
          const SizedBox(height: 12),
          TextField(controller: _secondary, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Secondary DNS IP', hintText: '1.0.0.1')),
          const SizedBox(height: 12),
          TextField(controller: _host, decoration: const InputDecoration(labelText: 'Hostname (optional)', hintText: 'dns.example.com')),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('Save DNS')),
      ],
    );
  }
}
