import 'dart:async';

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

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    )..repeat();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  Future<void> _refresh() async {
    if (_requestInFlight) return;
    _requestInFlight = true;
    try {
      final count = await _auth.getOnlineUserCount();
      if (mounted && (count != _count || _loading)) {
        setState(() {
          _count = count;
          _loading = false;
        });
        if (count != null && !_pulseController.isAnimating) {
          _pulseController.repeat();
        } else if (count == null && _pulseController.isAnimating) {
          _pulseController.stop();
        }
      }
    } catch (_) {
      if (mounted && _loading) setState(() => _loading = false);
    } finally {
      _requestInFlight = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final online = _count != null;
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
                      'Connected Users',
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      _count == null
                          ? (_loading ? 'Checking live status…' : 'Live count unavailable')
                          : 'Currently using VOIDCORE VPN',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Text(
                _count?.toString() ?? '—',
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
