import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/vpn_channel.dart';
import '../state/app_state.dart';
import 'theme.dart';

class GamingVpnPage extends StatefulWidget {
  const GamingVpnPage({super.key});

  @override
  State<GamingVpnPage> createState() => _GamingVpnPageState();
}

class _GamingVpnPageState extends State<GamingVpnPage> {
  static const _host = 'mc.hypixel.net';
  static const _port = 25565;
  static const _purple = Color(0xFF9B72F2);
  final List<int?> _samples = [];
  Timer? _timer;
  bool _testing = false;
  int? _ping;
  double? _packetLoss;
  int? _jitter;
  String? _error;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _sample());
    WidgetsBinding.instance.addPostFrameCallback((_) => _sample());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _sample() async {
    if (!mounted || _testing) return;
    final state = AppScope.read(context);
    if (!state.isConnected) {
      if (_ping != null || _packetLoss != null || _jitter != null) {
        setState(() {
          _ping = null;
          _packetLoss = null;
          _jitter = null;
          _samples.clear();
          _error = null;
        });
      }
      return;
    }

    setState(() {
      _testing = true;
      _error = null;
    });
    final watch = Stopwatch()..start();
    int? result;
    Socket? socket;
    try {
      socket = await Socket.connect(
        _host,
        _port,
        timeout: const Duration(seconds: 4),
      );
      watch.stop();
      result = watch.elapsedMilliseconds;
    } catch (_) {
      watch.stop();
    } finally {
      socket?.destroy();
    }

    if (!mounted) return;
    _samples.add(result);
    if (_samples.length > 20) _samples.removeAt(0);
    final attempts = _samples.length;
    final failures = _samples.where((sample) => sample == null).length;
    final successful = _samples.whereType<int>().toList();
    final differences = <int>[];
    for (var i = 1; i < successful.length; i++) {
      differences.add((successful[i] - successful[i - 1]).abs());
    }
    setState(() {
      _ping = result;
      _packetLoss = attempts == 0 ? null : failures * 100 / attempts;
      _jitter = differences.isEmpty
          ? null
          : (differences.reduce((a, b) => a + b) / differences.length).round();
      _testing = false;
      if (result == null) _error = 'Hypixel probe timed out or was unreachable';
    });
  }

  _ConnectionQuality _quality(bool connected) {
    if (!connected) return _ConnectionQuality.disconnected;
    if (_samples.isEmpty) {
      return _ConnectionQuality.testing;
    }
    final loss = _packetLoss ?? 100;
    if (_ping == null || _jitter == null) return loss >= 100 ? _ConnectionQuality.poor : _ConnectionQuality.testing;
    final ping = _ping!;
    final jitter = _jitter!;
    if (ping <= 60 && loss <= 1 && jitter <= 10) return _ConnectionQuality.excellent;
    if (ping <= 100 && loss <= 2 && jitter <= 20) return _ConnectionQuality.stable;
    if (ping <= 180 && loss <= 5 && jitter <= 35) return _ConnectionQuality.moderate;
    if (ping <= 250 && loss <= 10 && jitter <= 60) return _ConnectionQuality.unstable;
    return _ConnectionQuality.poor;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final vpnConnected = AppScope.of(context).isConnected;
    final quality = _quality(vpnConnected);
    final color = quality.color;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Gaming VPN'),
        actions: [
          IconButton(
            tooltip: 'Run Hypixel test',
            onPressed: vpnConnected && !_testing ? _sample : null,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF21143D), Color(0xFF11111B), Color(0xFF171126)],
                ),
                border: Border.all(color: _purple.withValues(alpha: .38)),
                boxShadow: [
                  BoxShadow(color: _purple.withValues(alpha: .12), blurRadius: 28, offset: const Offset(0, 10)),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(color: _purple.withValues(alpha: .18), borderRadius: BorderRadius.circular(14)),
                        child: const Icon(Icons.sports_esports_rounded, color: Color(0xFFC6A9FF), size: 25),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('VOIDCORE GAMING', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, letterSpacing: 1.1)),
                            SizedBox(height: 3),
                            Text('MINECRAFT JAVA  ·  HYPIXEL', style: TextStyle(color: Color(0xFFB8A7D8), fontSize: 11, letterSpacing: .7)),
                          ],
                        ),
                      ),
                      Icon(Icons.radar_rounded, color: _purple.withValues(alpha: .95), size: 25),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(color: color, shape: BoxShape.circle, boxShadow: [BoxShadow(color: color.withValues(alpha: .65), blurRadius: 12, spreadRadius: 2)]),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          quality.label,
                          style: TextStyle(color: color, fontSize: 27, fontWeight: FontWeight.w800),
                        ),
                      ),
                      if (_testing)
                        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFC6A9FF))),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    !vpnConnected ? 'Connect VOIDCORE VPN to start testing' : quality.description,
                    style: const TextStyle(color: Color(0xFFC3B9D5), fontSize: 12),
                  ),
                  const SizedBox(height: 18),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: LinearProgressIndicator(
                      minHeight: 5,
                      value: quality.score,
                      backgroundColor: Colors.white.withValues(alpha: .10),
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(child: _MetricCard(title: 'PING', value: _ping == null ? '—' : '$_ping ms', icon: Icons.speed_rounded, color: _metricColor(_ping, 60, 100, 180))),
                const SizedBox(width: 10),
                Expanded(child: _MetricCard(title: 'PACKET LOSS', value: _packetLoss == null ? '—' : '${_packetLoss!.toStringAsFixed(1)}%', icon: Icons.inventory_2_rounded, color: _lossColor(_packetLoss))),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _MetricCard(title: 'JITTER', value: _jitter == null ? '—' : '$_jitter ms', icon: Icons.waves_rounded, color: _metricColor(_jitter, 10, 20, 35))),
                const SizedBox(width: 10),
                Expanded(child: _MetricCard(title: 'CONNECTION', value: quality.label, icon: Icons.network_check_rounded, color: color, compact: true)),
              ],
            ),
            const SizedBox(height: 18),
            Card(
              color: scheme.surfaceContainer,
              shape: roundedShape(kCardRadius, side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .7))),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.monitor_heart_rounded, color: scheme.primary),
                        const SizedBox(width: 9),
                        const Expanded(child: Text('HYPIXEL NETWORK TEST', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: .5))),
                        if (vpnConnected) const Text('LIVE', style: TextStyle(color: Color(0xFF22C55E), fontSize: 10, fontWeight: FontWeight.w800)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _InfoLine(label: 'Target', value: 'mc.hypixel.net:25565'),
                    _InfoLine(label: 'Test type', value: 'TCP connection latency'),
                    _InfoLine(label: 'Probe samples', value: '${_samples.length}/20'),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(_error!, style: TextStyle(color: scheme.error, fontSize: 12)),
                    ],
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: vpnConnected && !_testing ? _sample : null,
                        icon: const Icon(Icons.bolt_rounded),
                        label: Text(_testing ? 'TESTING…' : 'TEST HYPIXEL ROUTE'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'Packet Loss is an estimated failed-probe rate; Jitter is the average change between successful TCP connection times. This is not Minecraft server tick or hit-registration measurement. Results describe this device\'s route while its VPN is active.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.45),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final bool compact;

  const _MetricCard({required this.title, required this.value, required this.icon, required this.color, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: .65)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, size: 17, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(child: Text(title, style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: .6))),
          ]),
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: TextStyle(color: color, fontSize: compact ? 17 : 25, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  final String label;
  final String value;
  const _InfoLine({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [
      Expanded(child: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12))),
      Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
    ]),
  );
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

enum _ConnectionQuality {
  excellent('Excellent', 'Excellent route quality', Color(0xFF22C55E), 1),
  stable('Stable', 'Your route looks stable', Color(0xFF84CC16), .82),
  moderate('Moderate', 'Some latency variation detected', Color(0xFFEAB308), .62),
  unstable('Unstable', 'Route quality is fluctuating', Color(0xFFF97316), .38),
  poor('Poor', 'High latency or probe failures detected', Color(0xFFEF4444), .16),
  testing('Testing', 'Collecting enough samples…', Color(0xFF9B72F2), .08),
  disconnected('Disconnected', 'VPN is not connected', Color(0xFF8A8A98), 0);

  final String label;
  final String description;
  final Color color;
  final double score;
  const _ConnectionQuality(this.label, this.description, this.color, this.score);
}
