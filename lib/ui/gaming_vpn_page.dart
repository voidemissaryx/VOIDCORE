import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import '../models/settings.dart';
import '../services/chain_proxy.dart';
import '../services/proxy_uri.dart';
import '../state/app_state.dart';

class GamingVpnPage extends StatefulWidget {
  const GamingVpnPage({super.key});
  @override
  State<GamingVpnPage> createState() => _GamingVpnPageState();
}

class _GamingVpnPageState extends State<GamingVpnPage> {
  static const _targetHost = 'mc.hypixel.net';
  static const _targetPort = 25565;
  static const _purple = Color(0xFF9B72F2);
  static const _protocols = <String, String>{
    'vless': 'VLESS', 'vmess': 'VMess', 'trojan': 'Trojan', 'wireguard': 'WireGuard',
  };
  final _host = TextEditingController();
  final _port = TextEditingController();
  final _samples = <int?>[];
  Timer? _timer;
  bool _testing = false;
  bool _connecting = false;
  int? _ping;
  double? _loss;
  int? _jitter;
  String? _error;
  String _protocol = 'vless';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncFields(AppScope.read(context).gamingVpnConfig);
      _sample();
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) _sample();
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  void _syncFields(ChainProxy? config) {
    if (config == null) return;
    final info = ChainInfo.of(config.link);
    if (info == null) return;
    _protocol = info.uri.protocol;
    _host.text = info.uri.server;
    _port.text = info.uri.port.toString();
  }

  List<ChainProxy> _profiles(AppState state) => [
    if (state.gamingVpnConfig != null) state.gamingVpnConfig!,
    ...state.v2rayConfigs.where((c) => c.id != state.gamingVpnConfig?.id),
  ].where((c) {
    final info = ChainInfo.of(c.link);
    return info != null && _protocols.containsKey(info.uri.protocol);
  }).toList();

  Future<void> _importProfile() async {
    final input = TextEditingController();
    final name = TextEditingController();
    final state = AppScope.read(context);
    final result = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Import Gaming VPN profile'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Profile name')),
        const SizedBox(height: 12),
        TextField(controller: input, minLines: 2, maxLines: 5, decoration: const InputDecoration(labelText: 'VLESS / VMess / Trojan / WireGuard link or config')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Import')),
      ],
    ));
    if (result == true) {
      try {
        final parsed = parseChainProxies(input.text);
        final original = parsed.first;
        final info = ChainInfo.of(original.link);
        if (info == null || !_protocols.containsKey(info.uri.protocol)) {
          throw const FormatException('Choose VLESS, VMess, Trojan or WireGuard.');
        }
        final config = ChainProxy(id: original.id, name: name.text.trim().isEmpty ? original.name : name.text.trim(), link: original.link);
        state.saveGamingVpnConfig(config);
        if (mounted) setState(() { _protocol = info.uri.protocol; _syncFields(config); _error = null; });
      } catch (e) {
        if (mounted) setState(() => _error = e.toString().replaceFirst('FormatException: ', ''));
      }
    }
    input.dispose();
    name.dispose();
  }

  void _selectProtocol(String value, AppState state) {
    final candidates = _profiles(state).where((c) => ChainInfo.of(c.link)?.uri.protocol == value).toList();
    final current = state.gamingVpnConfig;
    final selected = candidates.where((c) => c.id == current?.id).firstOrNull ?? candidates.firstOrNull;
    if (selected != null) state.saveGamingVpnConfig(selected);
    setState(() {
      _protocol = value;
      if (selected != null) _syncFields(selected);
      _error = null;
    });
  }

  ChainProxy? _selectedProfile(AppState state) {
    final current = state.gamingVpnConfig;
    if (current == null) return null;
    final info = ChainInfo.of(current.link);
    return info?.uri.protocol == _protocol ? current : null;
  }

  Future<void> _saveServer(AppState state) async {
    final current = _selectedProfile(state);
    if (current == null) {
      setState(() => _error = 'Import or select a complete profile first. IP and Port alone cannot authenticate a VPN server.');
      return;
    }
    try {
      final old = ProxyUri.parse(current.link);
      final port = int.parse(_port.text.trim());
      if (port < 1 || port > 65535) throw const FormatException('Port must be between 1 and 65535.');
      final updatedUri = ProxyUri(protocol: old.protocol, server: _host.text.trim(), port: port, params: old.params, remark: old.remark);
      final updated = current.copyWith(link: updatedUri.toShareLink());
      state.saveGamingVpnConfig(updated);
      if (mounted) setState(() { _error = null; });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gaming VPN server settings saved.')));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('FormatException: ', ''));
    }
  }

  Future<void> _connect(AppState state) async {
    final config = _selectedProfile(state);
    if (config == null) {
      setState(() => _error = 'Import a complete profile for the selected protocol first.');
      return;
    }
    await _saveServer(state);
    if (!mounted) return;
    setState(() { _connecting = true; _error = null; });
    final ok = await state.connectGamingVpn();
    if (!mounted) return;
    setState(() {
      _connecting = false;
      if (!ok) _error = state.v2rayError ?? 'Gaming VPN connection failed.';
      _samples.clear();
      _ping = null; _loss = null; _jitter = null;
    });
    if (ok) _sample();
  }

  Future<void> _disconnect(AppState state) async {
    await state.disconnect();
    if (!mounted) return;
    setState(() { _samples.clear(); _ping = null; _loss = null; _jitter = null; _error = null; });
  }

  Future<void> _sample() async {
    if (!mounted || _testing) return;
    final state = AppScope.read(context);
    final isGaming = state.isConnected && state.activeV2rayId != null &&
        state.activeV2rayId == state.gamingVpnConfig?.id;
    if (!isGaming) {
      if (_ping != null || _loss != null || _jitter != null) {
        setState(() { _ping = null; _loss = null; _jitter = null; _samples.clear(); });
      }
      return;
    }
    _testing = true;
    final watch = Stopwatch()..start();
    int? result;
    Socket? socket;
    try {
      socket = await Socket.connect(_targetHost, _targetPort, timeout: const Duration(milliseconds: 850));
      watch.stop();
      result = watch.elapsedMilliseconds;
    } catch (_) {
      watch.stop();
    } finally {
      socket?.destroy();
    }
    if (!mounted) { _testing = false; return; }
    _samples.add(result);
    if (_samples.length > 30) _samples.removeAt(0);
    final good = _samples.whereType<int>().toList();
    final diffs = <int>[];
    for (var i = 1; i < good.length; i++) { diffs.add((good[i] - good[i - 1]).abs()); }
    setState(() {
      _ping = result;
      _loss = _samples.isEmpty ? null : _samples.where((v) => v == null).length * 100 / _samples.length;
      _jitter = diffs.isEmpty ? null : (diffs.reduce((a,b) => a+b) / diffs.length).round();
      _error = result == null ? 'Hypixel TCP probe failed. The server may not accept probes at this moment.' : null;
      _testing = false;
    });
  }

  _Quality _quality(bool gamingConnected) {
    if (!gamingConnected) return _Quality.disconnected;
    if (_samples.length < 3 || _ping == null || _jitter == null) return _Quality.testing;
    final loss = _loss ?? 100;
    if (loss >= 10 || _ping! > 250 || _jitter! > 60) return _Quality.unstable;
    if (loss > 2 || _ping! > 150 || _jitter! > 30) return _Quality.moderate;
    return _Quality.stable;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final gamingConnected = state.isConnected && state.activeV2rayId != null && state.activeV2rayId == state.gamingVpnConfig?.id;
    final busy = _connecting || state.v2rayConnecting || state.v2rayDisconnecting || state.isBusy;
    final quality = _quality(gamingConnected);
    final profiles = _profiles(state).where((c) => ChainInfo.of(c.link)?.uri.protocol == _protocol).toList();
    final selected = _selectedProfile(state);
    return Scaffold(
      appBar: AppBar(title: const Text('Gaming VPN'), actions: [
        IconButton(onPressed: _importProfile, tooltip: 'Import profile', icon: const Icon(Icons.add_link_rounded)),
      ]),
      body: SafeArea(child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF21143D), Color(0xFF11111B), Color(0xFF171126)]),
            border: Border.all(color: _purple.withValues(alpha: .38)),
            boxShadow: [BoxShadow(color: _purple.withValues(alpha: .12), blurRadius: 28, offset: const Offset(0, 10))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [
              Icon(Icons.sports_esports_rounded, color: Color(0xFFC6A9FF), size: 28),
              SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('VOIDCORE GAMING', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, letterSpacing: 1.1)),
                Text('MINECRAFT JAVA  ·  HYPIXEL', style: TextStyle(color: Color(0xFFB8A7D8), fontSize: 11, letterSpacing: .7)),
              ])),
              Icon(Icons.radar_rounded, color: Color(0xFFC6A9FF)),
            ]),
            const SizedBox(height: 22),
            Row(children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: quality.color, shape: BoxShape.circle, boxShadow: [BoxShadow(color: quality.color.withValues(alpha: .6), blurRadius: 12)])),
              const SizedBox(width: 10),
              Expanded(child: Text(quality.label, style: TextStyle(color: quality.color, fontSize: 27, fontWeight: FontWeight.w800))),
              if (_testing) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            ]),
            const SizedBox(height: 5),
            Text(gamingConnected ? quality.description : 'Connect Gaming VPN to start live network tests', style: const TextStyle(color: Color(0xFFC3B9D5), fontSize: 12)),
          ]),
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: _MetricCard(title: 'PING', value: _ping == null ? '—' : '$_ping ms', icon: Icons.speed_rounded, color: _metricColor(_ping, 60, 100, 180))),
          const SizedBox(width: 10),
          Expanded(child: _MetricCard(title: 'PACKET LOSS', value: _loss == null ? '—' : '${_loss!.toStringAsFixed(1)}%', icon: Icons.inventory_2_rounded, color: _lossColor(_loss))),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _MetricCard(title: 'JITTER', value: _jitter == null ? '—' : '$_jitter ms', icon: Icons.waves_rounded, color: _metricColor(_jitter, 10, 20, 35))),
          const SizedBox(width: 10),
          Expanded(child: _MetricCard(title: 'CONNECTION', value: quality.label, icon: Icons.network_check_rounded, color: quality.color, compact: true)),
        ]),
        const SizedBox(height: 18),
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('SERVER SETTINGS', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: .7)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _protocol,
            decoration: const InputDecoration(labelText: 'Protocol', border: OutlineInputBorder()),
            items: _protocols.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
            onChanged: gamingConnected || busy ? null : (v) { if (v != null) _selectProtocol(v, state); },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: selected != null && profiles.any((p) => p.id == selected.id) ? selected.id : null,
            decoration: const InputDecoration(labelText: 'Gaming profile', border: OutlineInputBorder()),
            hint: const Text('Select an imported profile'),
            items: profiles.map((p) => DropdownMenuItem(value: p.id, child: Text(p.name, overflow: TextOverflow.ellipsis))).toList(),
            onChanged: gamingConnected || busy ? null : (id) {
              final config = profiles.where((p) => p.id == id).firstOrNull;
              if (config == null) return;
              state.saveGamingVpnConfig(config);
              setState(() { _syncFields(config); _error = null; });
            },
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(flex: 3, child: TextField(controller: _host, enabled: !gamingConnected && !busy, decoration: const InputDecoration(labelText: 'Server IP / Host', border: OutlineInputBorder()))),
            const SizedBox(width: 10),
            Expanded(flex: 2, child: TextField(controller: _port, enabled: !gamingConnected && !busy, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Port', border: OutlineInputBorder()))),
          ]),
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: gamingConnected || busy ? null : () => _saveServer(state), icon: const Icon(Icons.save_rounded), label: const Text('SAVE SERVER SETTINGS')),
          const SizedBox(height: 8),
          TextButton.icon(onPressed: gamingConnected || busy ? null : _importProfile, icon: const Icon(Icons.add_link_rounded), label: const Text('Import a new profile')),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: scheme.error, fontSize: 12))),
        ]))),
        const SizedBox(height: 16),
        SizedBox(height: 54, child: FilledButton.icon(
          onPressed: busy ? null : gamingConnected ? () => _disconnect(state) : () => _connect(state),
          icon: Icon(gamingConnected ? Icons.power_settings_new_rounded : Icons.bolt_rounded),
          label: Text(busy ? 'PLEASE WAIT…' : gamingConnected ? 'DISCONNECT' : 'CONNECT'),
          style: FilledButton.styleFrom(backgroundColor: gamingConnected ? const Color(0xFFB64255) : scheme.primary, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
        )),
        const SizedBox(height: 14),
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('LIVE NETWORK TEST', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          _InfoLine(label: 'Target', value: '$_targetHost:$_targetPort'),
          _InfoLine(label: 'Update interval', value: '1 second'),
          _InfoLine(label: 'Samples', value: '${_samples.length}/30'),
          _InfoLine(label: 'VPN profile', value: selected?.name ?? 'Not selected'),
        ]))),
        Padding(padding: const EdgeInsets.all(4), child: Text(
          'Ping is TCP connection time to the game endpoint. Packet Loss is the failed-probe percentage over the latest 30 attempts; Jitter is the average change between successful samples. These are route estimates, not Minecraft server tick or hit-registration measurements. Frequent probing may add a small amount of network traffic.',
          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.45),
        )),
      ])),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String title, value;
  final IconData icon;
  final Color color;
  final bool compact;
  const _MetricCard({required this.title, required this.value, required this.icon, required this.color, this.compact = false});
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(color: theme.colorScheme.surfaceContainer, borderRadius: BorderRadius.circular(19), border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: .65))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Icon(icon, size: 17, color: theme.colorScheme.onSurfaceVariant), const SizedBox(width: 6), Expanded(child: Text(title, style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: .6)))]),
        const SizedBox(height: 12),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: TextStyle(color: color, fontSize: compact ? 17 : 25, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()]))),
      ]),
    );
  }
}
class _InfoLine extends StatelessWidget {
  final String label, value;
  const _InfoLine({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [
    Expanded(child: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12))),
    Flexible(child: Text(value, textAlign: TextAlign.end, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
  ]));
}
Color _metricColor(int? value, int good, int fair, int moderate) {
  if (value == null) return const Color(0xFF9B72F2);
  if (value <= good) return const Color(0xFF22C55E);
  if (value <= fair) return const Color(0xFF84CC16);
  if (value <= moderate) return const Color(0xFFEAB308);
  return const Color(0xFFEF4444);
}
Color _lossColor(double? value) {
  if (value == null) return const Color(0xFF9B72F2);
  if (value <= 1) return const Color(0xFF22C55E);
  if (value <= 2) return const Color(0xFF84CC16);
  if (value <= 5) return const Color(0xFFEAB308);
  return const Color(0xFFEF4444);
}
enum _Quality {
  stable('Stable', 'Your route looks stable', Color(0xFF22C55E)),
  moderate('Moderate', 'Some latency variation detected', Color(0xFFEAB308)),
  unstable('Unstable', 'High latency or packet loss detected', Color(0xFFEF4444)),
  testing('Testing', 'Collecting network samples…', Color(0xFF9B72F2)),
  disconnected('Disconnected', 'Gaming VPN is not connected', Color(0xFF8A8A98));
  final String label, description;
  final Color color;
  const _Quality(this.label, this.description, this.color);
}
