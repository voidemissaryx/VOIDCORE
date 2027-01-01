import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/settings.dart';
import '../services/my_ip.dart';
import '../services/vpn_channel.dart';
import '../services/voidcore_auth.dart';
import '../state/app_state.dart';
import 'voidcore_account_page.dart';
import 'format.dart';
import 'theme.dart';

/// Connected colour; stays green whatever theme colour is picked.
const _green = Color(0xFF1FA463);
const _tabular = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

// Layout constants: the power button is positioned from these.
const _pad = 24.0;
const _rowHeight = 124.0;
const _button = 116.0;

/// Home status card: state, power button, duration, ping and exit IPs (the connection's
/// settings are on the ConnectionCard above it).
class StatusCard extends StatefulWidget {
  const StatusCard({super.key});

  @override
  State<StatusCard> createState() => _StatusCardState();
}

class _StatusCardState extends State<StatusCard> {
  /// Ticks the connection duration.
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final state = AppScope.read(context);
      if (mounted && state.isConnected && state.activeV2rayId == null && !state.v2rayConnecting && !state.v2rayDisconnecting && !state.v2raySmartConnecting) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final v2rayOwnsTunnel = state.activeV2rayId != null || state.v2rayConnecting || state.v2rayDisconnecting || state.v2raySmartConnecting;
    final homeStatus = v2rayOwnsTunnel ? VpnStatus.disconnected : state.status;
    final homeConnected = homeStatus == VpnStatus.connected;
    final failed = homeStatus == VpnStatus.disconnected && !v2rayOwnsTunnel && (state.error != null || state.quotaLimitReached);
    final (rawTitle, rawSubtitle) = switch (homeStatus) {
      // Psiphon / Tor say what they're doing: progress while connecting, or reconnecting.
      VpnStatus.connected => (
        'CONNECTED',
        state.exitDetail ?? 'Tap to disconnect',
      ),
      VpnStatus.connecting => (
        state.connectedAt == null ? 'CONNECTING' : 'RECONNECTING',
        state.exitDetail ?? 'Starting the tunnel…',
      ),
      VpnStatus.disconnecting => ('DISCONNECTING', 'Stopping the tunnel…'),
      VpnStatus.disconnected when state.quotaLimitReached => ('LIMIT REACHED', 'Your subscription data allowance has been used up.'),
      VpnStatus.disconnected when failed => ('CONNECTION FAILED', state.error ?? 'Connection failed'),
      VpnStatus.disconnected => ('DISCONNECTED', 'Tap to connect'),
    };
    final title = state.quotaLimitReached ? 'LIMIT REACHED' : state.appearanceText('home', homeConnected ? 'connectedTitle' : failed ? 'failedTitle' : homeStatus == VpnStatus.connecting ? 'connectingTitle' : homeStatus == VpnStatus.disconnecting ? 'disconnectingTitle' : 'disconnectedTitle', rawTitle);
    final subtitleKey = homeConnected ? 'connectedSubtitle' : homeStatus == VpnStatus.connecting ? 'connectingSubtitle' : homeStatus == VpnStatus.disconnecting ? 'disconnectingSubtitle' : homeStatus == VpnStatus.disconnected && !failed ? 'disconnectedSubtitle' : '';
    final subtitle = subtitleKey.isEmpty ? rawSubtitle : state.appearanceText('home', subtitleKey, rawSubtitle);
    final titleColor = homeConnected
        ? _green
        : (failed ? scheme.error : scheme.onSurface);
    final muted = scheme.onSurfaceVariant;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      color: scheme.surface.withOpacity(.34),
      elevation: 0,
      shape: roundedShape(
        kHeroRadius,
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.75),
          width: 0.75,
        ),
      ),
      child: Stack(
        // Let the button's shadow spill past the card edge instead of being cut off.
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(kHeroRadius),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    scheme.primary.withOpacity(.16),
                    scheme.surface.withOpacity(.72),
                    scheme.secondary.withOpacity(.09),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(_pad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Title and hint on the left; space for the button on the right.
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: _rowHeight),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                title,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: titleColor,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              subtitle,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: muted,
                              ),
                            ),
                            if (homeConnected && state.connectedAt != null) ...[
                              const SizedBox(height: 4),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Symbols.timer_rounded, size: 18, color: muted),
                                  const SizedBox(width: 4),
                                  Text(
                                    formatDuration(DateTime.now().difference(state.connectedAt!)),
                                    style: theme.textTheme.titleMedium,
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 16 + _button),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _Metrics(),
              ],
            ),
          ),
          Positioned(
            right: _pad - 8,
            top: _pad - 8,
            width: _button + 16,
            height: _button + 16,
            child: const _PowerButton(),
          ),
        ],
      ),
    );
  }
}

/// Ping, exit IPs and LAN address in the BPB-style vertical card layout.
class _Metrics extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final voidCoreConnected = state.isConnected &&
        state.activeV2rayId == null &&
        !state.v2rayConnecting &&
        !state.v2rayDisconnecting &&
        !state.v2raySmartConnecting;
    final ips = voidCoreConnected ? state.myIps : null;
    final twoIps = state.mode.needsWorker && state.exitNode == ExitNode.worker;
    final refreshIps = voidCoreConnected ? state.refreshMyIps : null;

    Widget ip(IpInfo? info) {
      final text = !voidCoreConnected
          ? '—'
          : ips == null
              ? (state.loadingIps ? '…' : '—')
              : info == null
                  ? 'Unavailable'
                  : info.country == null
                      ? info.ip
                      : '${countryFlag(info.country!)} ${info.ip}';
      return Text(text, maxLines: 1, overflow: TextOverflow.ellipsis);
    }

    final lanIp = state.lanIp;
    final metrics = <Widget>[
      _Metric(
        icon: Symbols.speed_rounded,
        label: state.appearanceText('home', 'pingLabel', 'Ping'),
        value: voidCoreConnected ? const _PingButton() : const Text('—'),
      ),
      _Metric(
        icon: Symbols.location_on_rounded,
        label: state.appearanceText('home', 'myIpLabel', 'My IP'),
        value: ip(ips?.other ?? ips?.cloudflare),
        onTap: refreshIps,
      ),
      if (twoIps && voidCoreConnected)
        _Metric(
          icon: Symbols.location_on_rounded,
          label: state.appearanceText('home', 'myIpCloudflareLabel', 'My IP Cloudflare'),
          value: ip(ips?.cloudflare),
          onTap: refreshIps,
        ),
      _Metric(
        icon: Symbols.network_node_rounded,
        label: state.appearanceText('home', 'lanIpLabel', 'LAN IP'),
        value: Text(lanIp ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis),
        tooltip: state.appearanceText('home', 'lanIpCopyTooltip', 'Tap to copy'),
        onTap: lanIp == null
            ? null
            : () {
                Clipboard.setData(ClipboardData(text: lanIp));
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text('${state.appearanceText('home', 'lanIpCopied', 'Copied')} $lanIp')));
              },
      ),
    ];

    return Column(
      children: [
        for (var i = 0; i < metrics.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          metrics[i],
        ],
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  final IconData icon;
  final String label;
  final Widget value;
  final VoidCallback? onTap;
  final String tooltip;

  const _Metric({
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
    this.tooltip = 'Tap to refresh',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Row(
      children: [
        Expanded(
          flex: 4,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          flex: 6,
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: DefaultTextStyle.merge(
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600).merge(_tabular),
              child: SizedBox(
                height: 28,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: value,
                ),
              ),
            ),
          ),
        ),
      ],
    );
    final padded = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: content,
    );
    if (onTap == null) return padded;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: padded,
      ),
    );
  }
}

/// Bold bolt that tests the ping; shows the result next to it once measured.
class _PingButton extends StatelessWidget {
  const _PingButton();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final texts = state.appearanceFor('home')['texts'] as Map? ?? const {};
    final ping = state.pingMs;
    final color = theme.colorScheme.primary;
    return Tooltip(
      message: state.appearanceText('home', 'pingTest', 'Test ping'),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: state.pinging ? null : state.testPing,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 2, 8, 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (state.pinging)
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: color,
                  ),
                )
              else
                Icon(
                  Symbols.electric_bolt_rounded,
                  size: 22,
                  weight: 700,
                  color: color,
                ),
              const SizedBox(width: 6),
              Text(
                state.pinging
                    ? state.appearanceText('home', 'pingTesting', 'Testing')
                    : ping == null
                    ? state.appearanceText('home', 'pingTest', 'Test')
                    : (ping < 0 ? state.appearanceText('home', 'pingTimeout', 'Timeout') : '$ping ms'),
                style: TextStyle(
                  color: ping != null && ping < 0
                      ? theme.colorScheme.error
                      : color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Big round power button. The icon points down while disconnected and flips up when
/// connecting/connected; it glows when connected and shows a spinning ring while busy.
class _PowerButton extends StatefulWidget {
  const _PowerButton();

  @override
  State<_PowerButton> createState() => _PowerButtonState();
}

class _PowerButtonState extends State<_PowerButton> with SingleTickerProviderStateMixin {
  bool _pressed = false;
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1900),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _handlePowerTap(AppState state, VpnStatus homeStatus) async {
    if (homeStatus == VpnStatus.disconnected) {
      Map<String, dynamic>? user;
      try {
        user = await VoidcoreAuthService().currentUser();
        if (!mounted) return;
        if (user == null) {
          await showDialog<void>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              icon: Icon(
                Symbols.lock_person_rounded,
                size: 42,
                color: Theme.of(dialogContext).colorScheme.primary,
              ),
              title: Text(state.appearanceText('home', 'loginRequiredTitle', 'LOGIN REQUIRED')),
              content: Text(
                state.appearanceText('home', 'loginRequiredBody', 'Your VOIDCORE gateway is locked. Sign in to your VOIDCORE ID before starting a secure connection.'),
                textAlign: TextAlign.center,
              ),
              actionsAlignment: MainAxisAlignment.center,
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(state.appearanceText('home', 'notNowButton', 'NOT NOW')),
                ),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const VoidcoreAccountPage(),
                      ),
                    );
                  },
                  icon: const Icon(Symbols.login_rounded),
                  label: Text(state.appearanceText('home', 'signInButton', 'SIGN IN')),
                ),
              ],
            ),
          );
          return;
        }
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not verify your VOIDCORE ID. Check your connection and try again.'),
          ),
        );
        return;
      }

      // Check the server-authoritative remaining volume before starting any VPN mode.
      try {
        final result = await VoidcoreAuthService().commerceRequest({
          'action': 'entitlement',
        });
        if (!mounted) return;
        final raw = result['entitlement'];
        if (raw is Map) {
          final entitlement = Map<String, dynamic>.from(raw);
          final volume = (entitlement['volume_bytes'] as num?)?.toInt() ?? 0;
          final used = (entitlement['used_bytes'] as num?)?.toInt() ?? 0;
          final freeQuotaBlocked = entitlement['free_quota_blocked'] == true;
          if (freeQuotaBlocked || volume <= 0 || used >= volume) {
            state.quotaLimitReached = true;
            state.error = 'Limit Reached';
            state.notifyListeners();
            final purchase = await showDialog<bool>(
              context: context,
              barrierDismissible: true,
              builder: (dialogContext) {
                final colors = Theme.of(dialogContext).colorScheme;
                return AlertDialog(
                  icon: Icon(
                    Symbols.data_usage_rounded,
                    size: 42,
                    color: colors.primary,
                  ),
                  title: const Text('Limit reached'),
                  content: const Text(
                    'You have reached your limit. Purchase plans for more volume.',
                    textAlign: TextAlign.center,
                  ),
                  actionsAlignment: MainAxisAlignment.center,
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      style: TextButton.styleFrom(
                        foregroundColor: colors.onSurfaceVariant.withValues(alpha: .72),
                      ),
                      child: const Text('Dismiss'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.primary,
                        foregroundColor: colors.onPrimary,
                      ),
                      child: const Text('Purchase now'),
                    ),
                  ],
                );
              },
            );
            if (!mounted) return;
            if (purchase == true) {
              state.openStoreWorkspace?.call();
            }
            return;
          } else if (state.quotaLimitReached || state.error == 'Limit Reached') {
            state.quotaLimitReached = false;
            if (state.error == 'Limit Reached') state.error = null;
            if (state.v2rayError == 'Limit Reached') state.v2rayError = null;
            state.notifyListeners();
          }
        }
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not verify your plan volume. Please try again.'),
          ),
        );
        return;
      }
    }
    state.toggle();
  }

  /// Icon rotation in turns. It only ever grows by half a turn, so the icon always
  /// spins clockwise: down → up on connect, up → down on disconnect.
  double? _turns;
  bool? _up;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final v2rayOwnsTunnel = state.activeV2rayId != null || state.v2rayConnecting || state.v2rayDisconnecting || state.v2raySmartConnecting;
    final homeStatus = v2rayOwnsTunnel ? VpnStatus.disconnected : state.status;
    final busy = v2rayOwnsTunnel ? (state.v2rayConnecting || state.v2raySmartConnecting) : state.isBusy;
    final shouldPulse = state.isConnected || busy;
    if (shouldPulse && !_pulseController.isAnimating) {
      _pulseController.repeat(reverse: true);
    } else if (!shouldPulse && _pulseController.isAnimating) {
      _pulseController.stop();
    }
    final (Color fill, Color iconColor) = switch (homeStatus) {
      VpnStatus.connected => (_green, Colors.white),
      VpnStatus.disconnected => (
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
      ),
      _ => (scheme.primary, scheme.onPrimary),
    };
    final up =
        homeStatus == VpnStatus.connected ||
        homeStatus == VpnStatus.connecting;
    if (_up == null) {
      _turns = up ? 0 : 0.5;
    } else if (_up != up) {
      _turns = _turns! + 0.5;
    }
    _up = up;
    const duration = Duration(milliseconds: 500);

    return Semantics(
      button: true,
      label: v2rayOwnsTunnel ? 'VOIDCORE is disconnected' : homeStatus == VpnStatus.disconnected ? state.appearanceText('home', 'connectButton', 'Connect') : state.appearanceText('home', 'disconnectButton', 'Disconnect'),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (shouldPulse)
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: _pulseController,
                builder: (context, child) {
                  final t = Curves.easeInOut.transform(_pulseController.value);
                  return Transform.scale(
                    scale: 1.02 + (t * .12),
                    child: Opacity(
                      opacity: .48 - (t * .34),
                      child: Container(
                        width: _button,
                        height: _button,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: fill,
                            width: 2.2 - (t * .5),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          if (busy)
            Positioned.fill(
              child: CircularProgressIndicator(
                strokeWidth: 3,
                strokeCap: StrokeCap.round,
                color: fill,
              ),
            ),
          AnimatedScale(
            scale: _pressed ? 0.92 : 1,
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              width: _button,
              height: _button,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                // A slightly lighter top-left gives the button some depth.
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color.lerp(fill, Colors.white, 0.18)!, fill],
                ),
                boxShadow: [
                  // Coloured glow, stronger when connected.
                  BoxShadow(
                    color: fill.withValues(
                      alpha: state.isConnected ? 0.5 : 0.3,
                    ),
                    blurRadius: state.isConnected ? 32 : 24,
                    offset: const Offset(0, 10),
                  ),
                  // Tight contact shadow under the button.
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 8,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Material(
                type: MaterialType.transparency,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  // Always tappable: while connecting (Psiphon may search for a long time) it cancels.
                  // A connection attempt must remain cancellable. Only block taps
                  // during disconnecting or V2Ray's own transition states.
                  onTap: busy && homeStatus != VpnStatus.connecting
                      ? null
                      : v2rayOwnsTunnel
                          ? (state.activeV2rayId != null ? state.connect : null)
                          : () => _handlePowerTap(state, homeStatus),
                  onHighlightChanged: (v) => setState(() => _pressed = v),
                  child: Center(
                    child: AnimatedRotation(
                      turns: _turns!,
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.easeOutBack,
                      child: TweenAnimationBuilder<Color?>(
                        tween: ColorTween(end: iconColor),
                        duration: duration,
                        builder: (context, color, _) => Icon(
                          Symbols.power_settings_new_rounded,
                          size: 56,
                          weight: 600,
                          color: color,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
