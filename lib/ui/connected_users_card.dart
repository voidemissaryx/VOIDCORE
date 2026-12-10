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

class _ConnectedUsersCardState extends State<ConnectedUsersCard> {
  final _auth = VoidcoreAuthService();
  Timer? _timer;
  int? _count;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  Future<void> _refresh() async {
    try {
      final count = await _auth.getOnlineUserCount();
      if (mounted) setState(() { _count = count; _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final texts = AppScope.of(context).appearanceFor('home')['texts'] as Map? ?? const {};
    final scheme = theme.colorScheme;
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
          child: Row(children: [
            Icon(Symbols.groups_rounded, color: scheme.primary, size: 22),
            const SizedBox(width: 11),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text((texts['connectedUsersTitle'] ?? 'Connected Users').toString(), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                Text(_count == null
                    ? (_loading
                        ? (texts['connectedUsersLoading'] ?? 'Checking live status…').toString()
                        : (texts['connectedUsersSignedOut'] ?? 'Sign in to view live count').toString())
                    : (texts['connectedUsersSubtitle'] ?? 'Currently using VOIDCORE VPN').toString(),
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            )),
            Text(_count?.toString() ?? '—',
              style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: scheme.primary)),
            const SizedBox(width: 7),
            Container(width: 8, height: 8, decoration: const BoxDecoration(
              color: Color(0xFF35D98A), shape: BoxShape.circle,
            )),
          ]),
        ),
      ),
    );
  }
}
