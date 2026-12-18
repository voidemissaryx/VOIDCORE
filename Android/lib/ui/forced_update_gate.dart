import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:material_symbols_icons/symbols.dart';

import '../services/updates.dart';
import '../services/voidcore_auth.dart';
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
      final forceUpdateEnabled = await VoidcoreAuthService().publicForceUpdateEnabled();
      if (forceUpdateEnabled == false) {
        return ForcedUpdateResult(
          installedVersion: info.version,
          update: null,
          canContinue: true,
          checkedOnline: true,
          message: 'Forced updates are temporarily disabled by the administrator.',
        );
      }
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

  static const _background = Color(0xFF0B0A12);
  static const _panel = Color(0xFF171321);
  static const _currentVersion = Color(0xFF211B2B);
  static const _newVersion = Color(0xFF2B1B43);
  static const _muted = Color(0xFFB9B1C8);
  static const _accent = Color(0xFF8B45E8);

  @override
  Widget build(BuildContext context) {
    final update = result.update;
    final hasUpdate = update != null;

    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _VoidcoreUpdateMark(),
                  const SizedBox(height: 14),
                  const Text(
                    'VOIDCORE',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 25,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2.2,
                    ),
                  ),
                  const SizedBox(height: 9),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3A2028),
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: const Text(
                      'UPDATE REQUIRED',
                      style: TextStyle(
                        color: Color(0xFFFFB5C0),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.25,
                      ),
                    ),
                  ),
                  const SizedBox(height: 26),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: _panel,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: const Color(0xFF30263D)),
                    ),
                    child: Column(
                      children: [
                        Text(
                          hasUpdate
                              ? 'A Critical Update Is Required'
                              : 'Let’s Get You Back Online',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            height: 1.2,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          hasUpdate
                              ? 'Your current version is no longer supported. Please update VOIDCORE to the latest version to continue using the application.'
                              : 'We couldn’t confirm which version is currently required. Connect to the internet and check again before opening VOIDCORE.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: _muted,
                            fontSize: 14,
                            height: 1.6,
                          ),
                        ),
                        if (hasUpdate) ...[
                          const SizedBox(height: 24),
                          Row(
                            children: [
                              Expanded(
                                child: _VersionCard(
                                  label: 'CURRENT VERSION',
                                  value: result.installedVersion,
                                  background: _currentVersion,
                                  labelColor: const Color(0xFFA99BBE),
                                  valueColor: Colors.white,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _VersionCard(
                                  label: 'NEW VERSION',
                                  value: update.version,
                                  background: _newVersion,
                                  labelColor: const Color(0xFFC6A4FF),
                                  valueColor: const Color(0xFFC6A4FF),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          SizedBox(
                            width: double.infinity,
                            height: 54,
                            child: FilledButton(
                              onPressed: onUpdate,
                              style: FilledButton.styleFrom(
                                backgroundColor: _accent,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13),
                                ),
                              ),
                              child: const Text(
                                'UPDATE NOW',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.0,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 13),
                          Text(
                            result.checkedOnline
                                ? 'A newer release is available on GitHub.'
                                : 'Offline mode: using the last saved GitHub release information.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFF9D91AD),
                              fontSize: 11,
                              height: 1.45,
                            ),
                          ),
                        ] else ...[
                          if (result.message != null) ...[
                            const SizedBox(height: 16),
                            Text(
                              result.message!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Color(0xFFFF8D9B),
                                fontSize: 12,
                                height: 1.45,
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: FilledButton(
                              onPressed: onRetry,
                              style: FilledButton.styleFrom(
                                backgroundColor: _accent,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13),
                                ),
                              ),
                              child: const Text(
                                'TRY AGAIN',
                                style: TextStyle(fontWeight: FontWeight.w900),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'VOIDCORE • SECURE. SIMPLE. CONNECTED.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF8D829D),
                      fontSize: 10,
                      letterSpacing: 1.0,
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

class _VersionCard extends StatelessWidget {
  final String label;
  final String value;
  final Color background;
  final Color labelColor;
  final Color valueColor;

  const _VersionCard({
    required this.label,
    required this.value,
    required this.background,
    required this.labelColor,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: labelColor,
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: .65,
            ),
          ),
          const SizedBox(height: 7),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                color: valueColor,
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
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
