import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/settings.dart';
import '../state/app_state.dart';
import 'chip_menu.dart';
import 'connection_card.dart';
import 'format.dart';
import 'settings_page.dart';
import 'ip_changer_page.dart';
import 'dns_page.dart';
import 'smart_connection_card.dart';
import 'theme.dart';
import 'status_card.dart';
import 'update_banner.dart';
import 'v2rayng_page.dart';
import 'voidcore_account_page.dart';
import 'cf_accounts_page.dart';
import 'admin_dashboard_page.dart';
import 'tickets_page.dart';
import 'connected_users_card.dart';
import 'commerce_pages.dart';
import '../services/voidcore_auth.dart';
import '../services/ticket_service.dart';
import '../services/vpn_channel.dart';
import '../widgets/account_avatar.dart';

enum _AppSection { voidCore, v2rayNg, dnsChanger, ticket, store }
enum _DrawerTool { ticket, ipChanger }

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  // VOIDCORE is intentionally the default section on every app launch.
  _AppSection _section = _AppSection.voidCore;
  _DrawerTool? _selectedDrawerTool;
  late Future<bool> _adminStatus;
  final _ticketService = TicketService();
  Timer? _ticketUnreadTimer;
  int _unreadTicketMessages = 0;
  bool _loadingUnreadCount = false;
  int _coinBalance = 0;
  String _storeInitialCategory = 'Coins';
  AppState? _appState;

  @override
  void initState() {
    super.initState();
    _adminStatus = VoidcoreAuthService().isAdmin();
    _refreshUnreadTicketCount();
    _refreshCoinBalance();
    _ticketUnreadTimer = Timer.periodic(const Duration(seconds: 8), (_) => _refreshUnreadTicketCount());
  }

  @override
  void dispose() {
    _ticketUnreadTimer?.cancel();
    _appState?.openStoreWorkspace = null;
    super.dispose();
  }

  void _openStoreFromPurchase() {
    if (!mounted) return;
    setState(() {
      _section = _AppSection.store;
      _storeInitialCategory = 'Plan';
      _selectedDrawerTool = null;
    });
    _refreshCoinBalance();
  }

  Future<void> _refreshCoinBalance() async {
    try {
      final user = await VoidcoreAuthService().currentUser();
      final ownerId = (user?['id'] ?? 'guest').toString();
      final balance = await CommerceLocalStore.walletBalance(ownerId);
      if (mounted && balance != _coinBalance) setState(() => _coinBalance = balance);
    } catch (_) {
      // Keep the last known local wallet balance.
    }
  }

  Future<void> _refreshUnreadTicketCount() async {
    if (_loadingUnreadCount) return;
    _loadingUnreadCount = true;
    try {
      final tickets = await _ticketService.list();
      final count = tickets.fold<int>(
        0,
        (total, ticket) => total + ((ticket['unread_count'] as num?)?.toInt() ?? 0),
      );
      if (mounted && count != _unreadTicketMessages) {
        setState(() => _unreadTicketMessages = count);
      }
    } catch (_) {
      // Keep the last known count if the support service is temporarily unavailable.
    } finally {
      _loadingUnreadCount = false;
    }
  }

  void _refreshAdminStatus() {
    setState(() => _adminStatus = VoidcoreAuthService().isAdmin());
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    _appState = state;
    state.openStoreWorkspace = _openStoreFromPurchase;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      drawerScrimColor: Colors.black.withValues(alpha: .38),
      drawer: Drawer(
        backgroundColor: Colors.transparent,
        child: ClipRRect(
          borderRadius: const BorderRadius.horizontal(right: Radius.circular(28)),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 9, sigmaY: 9),
            child: Container(
              color: theme.colorScheme.surface.withValues(alpha: theme.brightness == Brightness.dark ? .78 : .88),
              child: SafeArea(
                child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                child: Row(children: [
                  Image.asset('assets/icons/ic_stat_vpn.png', width: 30, height: 30, fit: BoxFit.contain),
                  const SizedBox(width: 10),
                  Text((state.appearanceFor('navigation')['title'] ?? 'VOIDCORE VPN').toString(), style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                ]),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                child: Text(state.appearanceText('navigation', 'workspaceLabel', 'WORKSPACES'), style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant, letterSpacing: 1.1)),
              ),
              _WorkspaceButton(
                title: 'VOIDCORE',
                subtitle: state.cfAccounts.isNotEmpty ? 'Workers, Pages, WARP & MASQUE' : 'Verify Cloudflare token to unlock',
                icon: Symbols.shield_rounded,
                selected: _section == _AppSection.voidCore,
                onTap: () {
                  Navigator.pop(context);
                  if (state.cfAccounts.isEmpty) {
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CfAccountsPage()));
                  } else {
                    setState(() => _section = _AppSection.voidCore);
                  }
                },
              ),
              _WorkspaceButton(
                title: 'V2RayNG',
                subtitle: 'Independent profile manager',
                icon: Symbols.hub_rounded,
                selected: _section == _AppSection.v2rayNg,
                onTap: () { setState(() => _section = _AppSection.v2rayNg); Navigator.pop(context); },
              ),
              _WorkspaceButton(
                title: 'DNS Changer',
                subtitle: 'Choose public or custom DNS servers',
                icon: Symbols.dns_rounded,
                selected: _section == _AppSection.dnsChanger,
                onTap: () { setState(() => _section = _AppSection.dnsChanger); Navigator.pop(context); },
              ),
              _WorkspaceButton(
                title: 'Ticket',
                subtitle: 'Contact VOIDCORE support',
                icon: Symbols.confirmation_number_rounded,
                selected: _section == _AppSection.ticket,
                trailing: _unreadTicketMessages > 0
                    ? Container(
                        constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        decoration: const BoxDecoration(
                          color: Colors.red,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          _unreadTicketMessages > 99 ? '+99' : '$_unreadTicketMessages',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      )
                    : null,
                onTap: () async {
                  setState(() { _section = _AppSection.ticket; _selectedDrawerTool = null; });
                  Navigator.pop(context);
                  _refreshUnreadTicketCount();
                },
              ),
              _WorkspaceButton(
                title: 'VOIDCORE Store',
                subtitle: 'Plans, VCoins & purchases',
                icon: Symbols.storefront_rounded,
                selected: _section == _AppSection.store,
                onTap: () {
                  setState(() { _section = _AppSection.store; _storeInitialCategory = 'Coins'; _selectedDrawerTool = null; });
                  Navigator.pop(context);
                },
              ),
              ListTile(
                tileColor: theme.brightness == Brightness.dark ? Colors.white.withValues(alpha: .055) : scheme.surfaceContainerLow,
                selected: _selectedDrawerTool == _DrawerTool.ipChanger,
                selectedTileColor: scheme.primary.withValues(alpha: .14),
                selectedColor: scheme.primary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: Icon(Symbols.swap_horiz_rounded,
                    color: _selectedDrawerTool == _DrawerTool.ipChanger ? scheme.primary : null),
                title: const Text('IP Changer'),
                subtitle: const Text('View and refresh your public IP'),
                onTap: () {
                  setState(() => _selectedDrawerTool = _DrawerTool.ipChanger);
                  Navigator.pop(context);
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const IpChangerPage()),
                  );
                },
              ),
              const Spacer(),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: FutureBuilder<Map<String, dynamic>?>(
                  future: VoidcoreAuthService().currentUser(),
                  builder: (context, snapshot) {
                    final user = snapshot.data;
                    final metadata = user?['user_metadata'];
                    final username = VoidcoreAuthService.displayNameForUser(user);
                    final email = (user?['email'] ?? 'Tap to sign in').toString();
                    final verified = user?['email_confirmed_at'] != null;
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.of(context).push(MaterialPageRoute(builder: (_) => const VoidcoreAccountPage()))
                            .then((_) { if (mounted) { setState(() {}); _refreshAdminStatus(); _refreshCoinBalance(); } });
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                          child: Row(children: [
                            AccountAvatar(name: username, photoUrl: (metadata is Map ? metadata['avatar_url'] : null)?.toString(), radius: 28),
                            const SizedBox(width: 14),
                            Expanded(child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(username, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                                const SizedBox(height: 3),
                                Text(email, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                                if (user != null) ...[
                                  const SizedBox(height: 6),
                                  Text(verified ? 'VERIFIED ACCOUNT' : 'EMAIL NOT VERIFIED',
                                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800,
                                      color: verified ? Colors.green : scheme.tertiary)),
                                ],
                                const SizedBox(height: 4),
                                Text(state.cfAccounts.isNotEmpty ? 'CLOUDFLARE VERIFIED' : 'CLOUDFLARE NOT VERIFIED',
                                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800,
                                    letterSpacing: .35,
                                    color: state.cfAccounts.isNotEmpty ? Colors.green : scheme.tertiary)),
                              ],
                            )),
                            Icon(Symbols.chevron_right_rounded, color: scheme.onSurfaceVariant),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
                ),
              ),
            ),
          ),
        ),
      ),
      appBar: AppBar(
        scrolledUnderElevation: 0,
        backgroundColor: theme.colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        leadingWidth: 60,
        leading: Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Builder(builder: (context) => IconButton(
            tooltip: state.appearanceText('navigation', 'openMenu', 'Open navigation menu'),
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            padding: const EdgeInsets.all(10),
            icon: const Icon(Symbols.menu_rounded, size: 22),
            onPressed: () => Scaffold.of(context).openDrawer(),
          )),
        ),
        centerTitle: _section != _AppSection.voidCore,
        title: Text(_section == _AppSection.voidCore ? 'VOIDCORE' : _section == _AppSection.v2rayNg ? 'V2RayNG' : _section == _AppSection.dnsChanger ? 'DNS Changer' : _section == _AppSection.store ? 'VOIDCORE Store' : 'Support Tickets', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: _section == _AppSection.ticket ? [] : _section == _AppSection.voidCore ? [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(11),
              child: InkWell(
                borderRadius: BorderRadius.circular(11),
                onTap: () {
                  setState(() { _section = _AppSection.store; _storeInitialCategory = 'Coins'; _selectedDrawerTool = null; });
                  _refreshCoinBalance();
                },
                child: Container(
                  padding: const EdgeInsets.only(left: 12, right: 9),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(alpha: .72),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: scheme.outlineVariant.withValues(alpha: .65)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(CommerceLocalStore.formatCount(_coinBalance), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                      const SizedBox(width: 7),
                      const _VcoinCoinIcon(size: 22),
                      const SizedBox(width: 5),
                      Container(width: 1, height: 20, color: scheme.outlineVariant),
                      const SizedBox(width: 7),
                      Icon(Symbols.add_rounded, color: scheme.primary, size: 20),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),

          ChipMenu(values: AppMode.values, selected: state.device.appMode, label: (v) => v == AppMode.proxy ? 'Proxy mode' : 'VPN mode', onSelected: state.setAppMode, enabled: !state.isBusy),
          const SizedBox(width: 4),
          IconButton(tooltip: state.appearanceText('navigation', 'settingsLabel', 'Settings'), icon: const Icon(Symbols.settings_rounded), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsPage()))),
        ] : [],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        reverseDuration: const Duration(milliseconds: 220),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.035, 0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: _section == _AppSection.ticket
            ? const TicketInboxPage(key: ValueKey('workspace-ticket'), showAppBar: false)
            : _section == _AppSection.store
                ? StorePage(key: ValueKey('workspace-store-$_storeInitialCategory'), initialCategory: _storeInitialCategory, showAppBar: false)
                : _section == _AppSection.v2rayNg
            ? const V2rayNgPage(key: ValueKey('workspace-v2ray'))
            : _section == _AppSection.dnsChanger
                ? const DnsPage(key: ValueKey('workspace-dns'), showAppBar: false)
                : SafeArea(
                key: const ValueKey('workspace-voidcore'),
                bottom: false,
                child: SingleChildScrollView(
                  padding: EdgeInsets.only(bottom: MediaQuery.viewPaddingOf(context).bottom + 16),
                  child: Column(children: [
                    const UpdateBanner(),
                    _PlanBanner(),
                    const ConnectedUsersCard(),
                    if (state.needsReconnect) const _ReconnectBanner(),
                    const SizedBox(height: 16),
                    const ConnectionCard(),
                    const SizedBox(height: 12),
                    const SmartConnectionCard(),
                    const SizedBox(height: 16),
                    const StatusCard(),
                    const SizedBox(height: 16),
                    const _TrafficRow(),
                    const SizedBox(height: 16),
                    if (state.worker != null && state.mode.needsWorker) const _UsageCard(),
                  ]),
                ),
              ),
            ),
          ),
          if (state.quotaLimitReached)
            Positioned(
              top: 8,
              left: 12,
              right: 12,
              child: SafeArea(
                bottom: false,
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.error.withValues(alpha: .45),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: .18),
                          blurRadius: 18,
                          offset: const Offset(0, 7),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'LIMIT REACHED',
                                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                  color: Theme.of(context).colorScheme.onErrorContainer,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: .5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Your subscription data allowance has been used up.',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: Theme.of(context).colorScheme.onErrorContainer,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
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

/// Bundled vector coin mark: independent from the device emoji font set.
class _VcoinCoinIcon extends StatelessWidget {
  final double size;
  const _VcoinCoinIcon({this.size = 22, super.key});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _VcoinCoinPainter(),
  );
}

class _VcoinCoinPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide * .45;

    // Bright gold face with warm orange shading, similar to polished coin icons.
    final face = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFFFF3A6),
          Color(0xFFFFD447),
          Color(0xFFFFA51F),
          Color(0xFFE87913),
        ],
        stops: [0, .34, .72, 1],
      ).createShader(Offset.zero & size);
    final outerRim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * .105
      ..color = const Color(0xFFB9650D);
    final brightRim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * .055
      ..color = const Color(0xFFFFE88A);
    final innerRim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * .035
      ..color = const Color(0xFFFFF5C7).withValues(alpha: .9);

    canvas.drawCircle(center, radius, face);
    canvas.drawCircle(center, radius * .91, outerRim);
    canvas.drawCircle(center, radius * .82, brightRim);
    canvas.drawCircle(center, radius * .70, innerRim);

    // Keep the V intentionally small and understated in the center.
    final textPainter = TextPainter(
      text: TextSpan(
        text: 'V',
        style: TextStyle(
          color: const Color(0xFF9B4E08),
          fontSize: size.shortestSide * .39,
          fontWeight: FontWeight.w900,
          height: 1,
          shadows: [
            Shadow(
              color: const Color(0xFFFFF2B2).withValues(alpha: .7),
              offset: const Offset(0, 1),
              blurRadius: 1,
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    textPainter.paint(
      canvas,
      center - Offset(textPainter.width / 2, textPainter.height / 2),
    );

    final shine = Paint()
      ..color = Colors.white.withValues(alpha: .62)
      ..strokeWidth = size.shortestSide * .065
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(center.dx - radius * .48, center.dy - radius * .48),
      Offset(center.dx - radius * .20, center.dy - radius * .57),
      shine,
    );
  }

  @override
  bool shouldRepaint(covariant _VcoinCoinPainter oldDelegate) => false;
}

class _PlanBanner extends StatefulWidget {
  const _PlanBanner();

  @override
  State<_PlanBanner> createState() => _PlanBannerState();
}

class _PlanBannerState extends State<_PlanBanner> {
  static const int _freeQuotaBytes = 500 * 1024 * 1024;
  static const int _maxUsageBatchBytes = 1024 * 1024 * 1024;
  final _auth = VoidcoreAuthService();
  Timer? _usageTimer;
  Map<String, dynamic>? _entitlement;
  int _pendingUsageBytes = 0;
  bool _loadingUsage = false;
  DateTime? _lastUsageSync;

  @override
  void initState() {
    super.initState();
    _refreshUsage();
    _usageTimer = Timer.periodic(const Duration(seconds: 1), (_) => _refreshUsage());
  }

  @override
  void dispose() {
    _usageTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshUsage() async {
    if (_loadingUsage) return;
    _loadingUsage = true;
    try {
      final traffic = await VpnChannel.traffic();
      if (!mounted) return;
      if (traffic.pendingUsageBytes != _pendingUsageBytes) {
        setState(() => _pendingUsageBytes = traffic.pendingUsageBytes.clamp(0, 1 << 62).toInt());
      }

      final now = DateTime.now();
      final shouldRefresh = _entitlement == null ||
          _lastUsageSync == null ||
          now.difference(_lastUsageSync!).inSeconds >= 5;

      if (shouldRefresh) {
        final result = await _auth.commerceRequest({'action': 'entitlement'});
        final entitlement = result['entitlement'];
        if (mounted && entitlement is Map) {
          setState(() => _entitlement = Map<String, dynamic>.from(entitlement));
          _lastUsageSync = now;
        }
      }
    } catch (_) {
      // Retain the last server-confirmed entitlement while the app-state quota monitor retries.
    } finally {
      _loadingUsage = false;
    }
  }

  String _formatVolume(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final plan = (_entitlement?['plan_name'] ?? _entitlement?['planName'] ?? 'Free').toString();
    final volume = (_entitlement?['volume_bytes'] as num?)?.toInt() ?? _freeQuotaBytes;
    final used = (_entitlement?['used_bytes'] as num?)?.toInt() ?? 0;
    final remainingBytes = (volume - used - _pendingUsageBytes).clamp(0, volume).toInt();
    final remainingVolume = _formatVolume(remainingBytes);
    final expiresAt = DateTime.tryParse((_entitlement?['expires_at'] ?? '').toString());
    const tehranOffset = Duration(hours: 3, minutes: 30);
    final tehranNow = DateTime.now().toUtc().add(tehranOffset);
    final tehranExpiry = expiresAt?.toUtc().add(tehranOffset);
    final todayTehran = DateTime.utc(tehranNow.year, tehranNow.month, tehranNow.day);
    final expiryTehranDate = tehranExpiry == null
        ? null
        : DateTime.utc(tehranExpiry.year, tehranExpiry.month, tehranExpiry.day);
    final daysLeft = plan.toLowerCase() == 'free' || expiryTehranDate == null
        ? null
        : expiryTehranDate.difference(todayTehran).inDays.clamp(0, 36500);
    final subtitle = plan.toLowerCase() == 'free' ? 'Daily remaining volume' : 'Plan remaining volume';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: BoxDecoration(
          color: scheme.primary.withValues(alpha: theme.brightness == Brightness.dark ? .13 : .07),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: scheme.primary.withValues(alpha: .32)),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: .16),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(Symbols.card_membership_rounded, color: scheme.primary, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(plan, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text(subtitle, style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (daysLeft != null)
                  Text(
                    '$daysLeft days left',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                Text(
                  remainingVolume,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w900,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
class _WorkspaceButton extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final Widget? trailing;
  final VoidCallback onTap;
  const _WorkspaceButton({required this.title, required this.subtitle, required this.icon, required this.selected, this.trailing, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const darkTones = [.035, .065, .09, .05];
    final background = selected
        ? scheme.primary
        : theme.brightness == Brightness.dark
            ? Colors.white.withValues(alpha: darkTones[title == 'VOIDCORE' ? 0 : title == 'V2RayNG' ? 1 : title == 'DNS Changer' ? 2 : title == 'Ticket' ? 3 : 1])
            : scheme.surfaceContainerLow;
    final foreground = selected ? scheme.onPrimary : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(children: [
              Icon(icon, color: foreground),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: theme.textTheme.titleSmall?.copyWith(color: foreground, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: foreground.withValues(alpha: .78))),
              ])),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!]
              else if (selected) Icon(Symbols.check_circle_rounded, color: foreground, size: 20),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ReconnectBanner extends StatelessWidget {
  const _ReconnectBanner();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      shape: roundedShape(
        kCardRadius,
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.75),
          width: 0.75,
        ),
      ),
      color: Theme.of(context).colorScheme.surfaceContainer,
      elevation: 0,
      child: ListTile(
        leading: Icon(
          Symbols.sync_rounded,
          color: Theme.of(context).colorScheme.primary,
        ),
        title: const Text('Settings changed'),
        subtitle: const Text('Reconnect to apply them.'),
        trailing: FilledButton.tonal(
          onPressed: state.reconnect,
          child: const Text('Apply'),
        ),
      ),
    );
  }
}

const _tabular = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

/// Download and Upload cards (rate on top, session total below).
/// Always laid out so the connect button doesn't jump when the VPN connects.
class _TrafficRow extends StatelessWidget {
  const _TrafficRow();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final voidCoreOwnsTunnel = state.activeV2rayId == null && !state.v2rayConnecting && !state.v2rayDisconnecting && !state.v2raySmartConnecting;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _TrafficCard(
                  icon: Symbols.arrow_downward_rounded,
                  rate: state.downSpeed,
                  total: state.totalDown,
                  enabled: voidCoreOwnsTunnel,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _TrafficCard(
                  icon: Symbols.arrow_upward_rounded,
                  rate: state.upSpeed,
                  total: state.totalUp,
                  enabled: voidCoreOwnsTunnel,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrafficCard extends StatelessWidget {
  final IconData icon;
  final int rate;
  final int total;
  final bool enabled;
  const _TrafficCard({
    required this.icon,
    required this.rate,
    required this.total,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final scheme = theme.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      shape: roundedShape(
        kCardRadius,
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.75),
          width: 0.75,
        ),
      ),
      color: theme.colorScheme.surfaceContainer,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, weight: 600, color: muted),
                const SizedBox(width: 6),
                Text(
                  enabled ? '${formatBytes(rate)}/s' : '—',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600)
                      .merge(_tabular),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const SizedBox(height: 2),
            Text(
              enabled ? 'Total ${formatBytes(total)}' : 'Total —',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: muted)
                  .merge(_tabular),
            ),
          ],
        ),
      ),
    );
  }
}

/// Card with a title, a refresh button and a body, used by My IP and Usage.
class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool loading;
  final VoidCallback onRefresh;
  final List<Widget> children;
  const _InfoCard({
    required this.icon,
    required this.title,
    required this.loading,
    required this.onRefresh,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      shape: roundedShape(
        kCardRadius,
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.75),
          width: 0.75,
        ),
      ),
      color: theme.colorScheme.surfaceContainer,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
                IconButton(
                  tooltip: 'Refresh',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 24,
                    height: 24,
                  ),
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: loading ? null : onRefresh,
                  icon: loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Symbols.refresh_rounded, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
            // Padding(
            //   padding: const EdgeInsets.only(right: 0),
            // ),
          ],
        ),
      ),
    );
  }
}

/// Label on the left, [value] right-aligned.
class _KeyValue extends StatelessWidget {
  final String label;
  final Widget value;
  const _KeyValue(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Align(alignment: AlignmentDirectional.centerEnd, child: value),
        ),
      ],
    );
  }
}

class _UsageCard extends StatelessWidget {
  const _UsageCard();

  /// Workers free plan daily request limit (shared by the whole account).
  static const _limit = 100000;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final usage = state.usage;
    final style = theme.textTheme.bodyMedium?.merge(_tabular);
    return _InfoCard(
      icon: Symbols.data_usage_rounded,
      title: 'Requests · last 24h',
      loading: state.loadingUsage,
      onRefresh: state.refreshUsage,
      children: [
        if (usage != null) ...[
          _KeyValue(
            'This worker',
            Text(
              formatCount(usage.worker),
              style: style?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 10),
          _AccountUsage(total: usage.total, limit: _limit),
        ] else if (state.usageError == null)
          Text(
            state.loadingUsage ? 'Loading…' : '—',
            style: theme.textTheme.bodyMedium,
          ),
        if (state.usageError != null)
          Padding(
            padding: EdgeInsets.only(top: usage != null ? 8 : 0),
            child: Text(
              state.usageError!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }
}

/// "12,345 · 12.3%" with a bar against the daily limit.
class _AccountUsage extends StatelessWidget {
  final int total;
  final int limit;
  const _AccountUsage({required this.total, required this.limit});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ratio = total / limit;
    final style = theme.textTheme.bodyMedium?.merge(_tabular);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _KeyValue(
          'Account total',
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '${(ratio * 100).toStringAsFixed(1)}% · '),
                TextSpan(
                  text: formatCount(total),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            style: style,
          ),
        ),
        const SizedBox(height: 10),
        LinearProgressIndicator(
          value: ratio.clamp(0.0, 1.0),
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
          color: ratio >= 0.9 ? theme.colorScheme.error : null,
        ),
      ],
    );
  }
}
