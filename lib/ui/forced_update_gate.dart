import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:material_symbols_icons/symbols.dart';

import '../services/updates.dart';
import '../services/vpn_channel.dart';

/// Prevents access to the app until the installed build meets the latest
/// published GitHub release. The last successful release check is cached.
class ForcedUpdateGate extends StatefulWidget {
  final Widget child;
  const ForcedUpdateGate({super.key, required this.child});

  @override
  State<ForcedUpdateGate> createState() => _ForcedUpdateGateState();
}

class _ForcedUpdateGateState extends State<ForcedUpdateGate> {
  late Future<ForcedUpdateResult> _check;

  @override
  void initState() {
    super.initState();
    _check = _runCheck();
  }

  Future<ForcedUpdateResult> _runCheck() async {
    try {
      final info = await VpnChannel.appInfo().timeout(const Duration(seconds: 8));
      final client = http.Client();
      try {
        return await UpdateChecker(client).checkWithCache(
          installed: info.version,
          abis: info.abis,
        );
      } finally {
        client.close();
      }
    } catch (error) {
      return ForcedUpdateResult(
        installedVersion: 'Unknown',
        update: null,
        canContinue: false,
        checkedOnline: false,
        message: 'VOIDCORE could not verify this app version. Please try again. ($error)',
      );
    }
  }

  void _retry() {
    setState(() => _check = _runCheck());
  }

  Future<void> _openUpdate(AppUpdate update) async {
    final url = update.apkUrl ?? update.pageUrl;
    final opened = await VpnChannel.openUrl(url);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the update link. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ForcedUpdateResult>(
      future: _check,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done || !snapshot.hasData) {
          return const _UpdateCheckingScreen();
        }
        final result = snapshot.data!;
        if (result.canContinue && result.update == null) return widget.child;
        return PopScope(
          canPop: false,
          child: _ForcedUpdateScreen(
            result: result,
            onRetry: _retry,
            onUpdate: result.update == null ? null : () => _openUpdate(result.update!),
          ),
        );
      },
    );
  }
}

class _UpdateCheckingScreen extends StatelessWidget {
  const _UpdateCheckingScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _VoidcoreUpdateMark(),
                SizedBox(height: 26),
                CircularProgressIndicator(),
                SizedBox(height: 18),
                Text('Preparing your VOIDCORE experience…',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w600)),
                SizedBox(height: 8),
                Text('Checking for the latest required update.',
                  textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ForcedUpdateScreen extends StatelessWidget {
  final ForcedUpdateResult result;
  final VoidCallback onRetry;
  final VoidCallback? onUpdate;

  const _ForcedUpdateScreen({
    required this.result,
    required this.onRetry,
    required this.onUpdate,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final update = result.update;
    final hasUpdate = update != null;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _VoidcoreUpdateMark(),
                  const SizedBox(height: 28),
                  Icon(
                    hasUpdate ? Symbols.system_update_alt_rounded : Symbols.cloud_off_rounded,
                    size: 42,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    hasUpdate ? 'A New VOIDCORE Awaits!' : 'Let’s Get You Back Online',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    hasUpdate
                        ? 'This version has reached the end of its journey. Update VOIDCORE to unlock the app again and enjoy the latest improvements.'
                        : 'We couldn’t confirm which version is currently required. Connect to the internet and check again before opening VOIDCORE.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.55,
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (hasUpdate) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: theme.colorScheme.outlineVariant),
                      ),
                      child: Column(
                        children: [
                          _VersionLine(label: 'Installed version', value: result.installedVersion),
                          const SizedBox(height: 12),
                          _VersionLine(label: 'Required version', value: update.version, emphasized: true),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: FilledButton.icon(
                        onPressed: onUpdate,
                        icon: const Icon(Symbols.rocket_launch_rounded),
                        label: const Text('UPDATE NOW', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      result.checkedOnline
                          ? 'A newer release is available on GitHub.'
                          : 'Offline mode: using the last saved GitHub release information.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ] else ...[
                    if (result.message != null)
                      Text(result.message!, textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: FilledButton.icon(
                        onPressed: onRetry,
                        icon: const Icon(Symbols.refresh_rounded),
                        label: const Text('TRY AGAIN'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 26),
                  Text(
                    'UPDATE REQUIRED · VOIDCORE SECURITY',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VersionLine extends StatelessWidget {
  final String label;
  final String value;
  final bool emphasized;

  const _VersionLine({required this.label, required this.value, this.emphasized = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
        Text(value, style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w800,
          color: emphasized ? theme.colorScheme.primary : theme.colorScheme.onSurface,
        )),
      ],
    );
  }
}

class _VoidcoreUpdateMark extends StatelessWidget {
  const _VoidcoreUpdateMark();

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      width: 76,
      height: 76,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [primary, Color.lerp(primary, Colors.black, .42)!],
        ),
        boxShadow: [BoxShadow(color: primary.withValues(alpha: .24), blurRadius: 28, offset: const Offset(0, 10))],
      ),
      child: const Icon(Symbols.bolt_rounded, color: Colors.white, size: 42),
    );
  }
}
