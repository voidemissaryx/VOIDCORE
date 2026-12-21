import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/voidcore_auth.dart';
import '../state/app_state.dart';

class ConnectedUsersCard extends StatefulWidget {
  const ConnectedUsersCard({super.key});

  @override
  State<ConnectedUsersCard> createState() => _ConnectedUsersCardState();
}

class _ConnectedUsersCardState extends State<ConnectedUsersCard>
    with SingleTickerProviderStateMixin {
  final _auth = VoidcoreAuthService();
  Timer? _timer;
  late final AnimationController _pulseController;
  int? _count;
  bool _loading = true;
  bool _requestInFlight = false;
  Timer? _estimateTimer;
  Timer? _settingsRefreshTimer;
  bool _randomizedEnabled = false;
  bool _manualEnabled = false;
  int _manualCount = 0;
  int _randomizedCount = 0;
  int? _lastTimeBand;
  final _random = math.Random();

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    )..repeat();
    _refresh();
    _loadEstimateSettings();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
    _estimateTimer = Timer.periodic(const Duration(seconds: 2), (_) => _advanceEstimate());
    _settingsRefreshTimer = Timer.periodic(const Duration(seconds: 15), (_) => _loadEstimateSettings());
  }

  Future<void> _loadEstimateSettings() async {
    try {
      final result = await _auth.vpnServiceStatusRequest();
      final service = Map<String, dynamic>.from(result['service'] as Map? ?? {});
      if (!mounted) return;
      setState(() {
        _randomizedEnabled = service['randomized_connected_users'] == true;
        _manualEnabled = service['manual_connected_users'] == true;
        _manualCount = (service['manual_connected_users_count'] as num?)?.toInt() ?? 0;
        if (!_randomizedEnabled) _randomizedCount = 0;
        if (_randomizedEnabled && _lastTimeBand == null) {
          final band = _timeBand();
          _lastTimeBand = band.index;
          _randomizedCount = _random.nextInt(band.max - band.min + 1) + band.min;
        }
      });
    } catch (_) {
      // Real online count remains available even if estimate settings cannot load.
    }
  }

  ({int min, int max, bool descending, int index}) _timeBand() {
    final iranNow = DateTime.now().toUtc().add(const Duration(hours: 3, minutes: 30));
    final hour = iranNow.hour;
    if (hour < 7) return (min: 0, max: 10, descending: false, index: 0);
    if (hour < 11) return (min: 10, max: 20, descending: false, index: 1);
    if (hour < 16) return (min: 20, max: 30, descending: false, index: 2);
    if (hour < 20) return (min: 30, max: 35, descending: false, index: 3);
    return (min: 20, max: 35, descending: true, index: 4);
  }

  void _advanceEstimate() {
    if (!_randomizedEnabled || !mounted) return;
    final band = _timeBand();
    setState(() {
      if (_lastTimeBand != band.index) {
        _lastTimeBand = band.index;
        _randomizedCount = _random.nextInt(band.max - band.min + 1) + band.min;
        return;
      }
      final step = _random.nextInt(3) + 1;
      final increase = !band.descending && _random.nextBool();
      final next = band.descending
          ? _randomizedCount - step
          : _randomizedCount + (increase ? step : -step);
      _randomizedCount = band.descending && next < band.min
          ? band.max
          : next.clamp(band.min, band.max).toInt();
    });
  }

  String _formatCount(int value) {
    final raw = value.toString();
    return raw.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');
  }

  Future<void> _refresh() async {
    if (_requestInFlight) return;
    _requestInFlight = true;
    try {
      final count = await _auth.getOnlineUserCount();
      if (mounted) {
        setState(() {
          _count = count;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    } finally {
      _requestInFlight = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _estimateTimer?.cancel();
    _settingsRefreshTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final online = _count != null;
    final realCount = _count ?? 0;
    final estimateCount = (_randomizedEnabled ? _randomizedCount : 0) + (_manualEnabled ? _manualCount : 0);
    final displayCount = realCount + estimateCount;
    final hasEstimate = estimateCount > 0;
    final onlineColor = online ? const Color(0xFF35D98A) : scheme.onSurfaceVariant;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .7)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Icon(Symbols.groups_rounded, color: scheme.primary, size: 22),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasEstimate ? 'Estimated Connected Users' : 'Connected Users',
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      _count == null
                          ? (_loading ? 'Checking live status…' : 'Live count unavailable')
                          : hasEstimate ? '${_formatCount(realCount)} real online · ${_formatCount(estimateCount)} estimated' : 'Currently using VOIDCORE VPN',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Text(
                _count == null ? '—' : _formatCount(displayCount),
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: scheme.primary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 18,
                height: 18,
                child: AnimatedBuilder(
                  animation: _pulseController,
                  builder: (context, _) {
                    final phase = _pulseController.value;
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        if (online)
                          Opacity(
                            opacity: (1 - phase) * .75,
                            child: Transform.scale(
                              scale: .45 + phase * 1.65,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(color: onlineColor, width: 1.5),
                                ),
                                child: const SizedBox(width: 16, height: 16),
                              ),
                            ),
                          ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: onlineColor,
                            shape: BoxShape.circle,
                            boxShadow: online
                                ? [BoxShadow(color: onlineColor.withValues(alpha: .45), blurRadius: 7, spreadRadius: 1)]
                                : const [],
                          ),
                          child: const SizedBox(width: 8, height: 8),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
