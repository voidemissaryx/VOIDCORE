import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../state/app_state.dart';

/// Displays the real public exit IP and requests a VPN reconnection.
/// It never fabricates an IP address: the value is refreshed from the active tunnel.
class IpChangerPage extends StatefulWidget {
  const IpChangerPage({super.key});

  @override
  State<IpChangerPage> createState() => _IpChangerPageState();
}

class _IpChangerPageState extends State<IpChangerPage> {
  bool _changing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.read(context).refreshMyIps();
    });
  }

  Future<void> _refresh() async {
    final state = AppScope.read(context);
    if (!state.isConnected) return;
    await state.refreshMyIps();
  }

  Future<void> _changeIp() async {
    final state = AppScope.read(context);
    if (_changing || !state.isConnected || state.isBusy) return;

    setState(() => _changing = true);
    final previousIp = state.myIps?.other?.ip;
    try {
      await state.reconnect();
      if (!mounted) return;
      if (state.isConnected) {
        await state.refreshMyIps();
      }
      if (!mounted) return;

      final currentIp = state.myIps?.other?.ip;
      final changed = currentIp != null && previousIp != null &&
          currentIp != previousIp;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            changed
                ? 'Public IP changed successfully.'
                : currentIp == null
                    ? 'Reconnected, but the public IP could not be checked.'
                    : 'Reconnected. Your public IP stayed the same.',
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not change IP: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _changing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ip = state.myIps?.other?.ip;

    return Scaffold(
      appBar: AppBar(title: const Text('IP Changer')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            color: scheme.surfaceContainer,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: scheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Symbols.public_rounded, color: scheme.primary),
                      const SizedBox(width: 9),
                      Text(
                        'CURRENT IP',
                        style: theme.textTheme.labelLarge?.copyWith(
                          letterSpacing: 1.1,
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Refresh IP',
                        onPressed: state.loadingIps || !state.isConnected
                            ? null
                            : _refresh,
                        icon: state.loadingIps
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Symbols.refresh_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SelectableText(
                    ip ?? (state.loadingIps ? 'Checking…' : '— — — —'),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: .5,
                      fontFeatures: const [],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    state.isConnected
                        ? (state.myIps?.other?.country == null
                            ? 'Public IP through the active VOIDCORE tunnel'
                            : 'Public IP through VOIDCORE · ${state.myIps!.other!.country}')
                        : 'Connect VOIDCORE to check your public IP.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 54,
            child: FilledButton.icon(
              onPressed: !state.isConnected || state.isBusy || _changing
                  ? null
                  : _changeIp,
              icon: _changing
                  ? const SizedBox(
                      width: 19,
                      height: 19,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Symbols.swap_horiz_rounded),
              label: Text(_changing ? 'Changing…' : 'Change IP'),
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Change IP reconnects the active VPN tunnel and checks the real public IP again. '
            'A new IP is not guaranteed; the VPN provider may assign the same exit IP. '
            'VOIDCORE does not generate fake IP addresses.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
