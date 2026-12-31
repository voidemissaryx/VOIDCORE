import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/voidcore_auth.dart';
import '../services/ticket_service.dart';
import 'admin_users_page.dart';
import 'admin_services_page.dart';
import 'admin_dns_page.dart';
import 'tickets_page.dart';
import 'commerce_pages.dart';

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  bool _loading = true;
  String? _error;
  int _selectedIndex = 0;
  Map<String, dynamic> _permissions = {};
  int _unreadMessageCount = 0;
  bool _refreshingUnread = false;
  Timer? _unreadRefreshTimer;
  String _searchQuery = '';
  final Set<String> _expandedGroups = {'General', 'Management', 'Store & Finance', 'System'};

  @override
  void initState() {
    super.initState();
    _loadAccess();
  }

  @override
  void dispose() {
    _unreadRefreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshUnreadMessageCount() async {
    if (_refreshingUnread || !_can('manage_tickets')) return;
    _refreshingUnread = true;
    try {
      final tickets = await TicketService().list(admin: true);
      final count = tickets.fold<int>(
        0,
        (total, ticket) => total + ((ticket['unread_count'] as num?)?.toInt() ?? 0),
      );
      if (mounted && count != _unreadMessageCount) {
        setState(() => _unreadMessageCount = count);
      }
    } catch (_) {
      // Keep the last known count if the inbox is temporarily unavailable.
    } finally {
      _refreshingUnread = false;
    }
  }

  Future<void> _loadAccess() async {
    try {
      final result = await VoidcoreAuthService().adminRequest({'action': 'my-access'});
      final value = result['permissions'];
      if (!mounted) return;
      setState(() {
        _permissions = value is Map ? Map<String, dynamic>.from(value) : {};
        _loading = false;
        final available = _buildSections();
        _selectedIndex = available.isEmpty ? 0 : available.indexWhere((s) => s.title == 'Accounts');
        if (_selectedIndex < 0) _selectedIndex = 0;
      });
      if (_can('manage_tickets')) {
        _refreshUnreadMessageCount();
        _unreadRefreshTimer?.cancel();
        _unreadRefreshTimer = Timer.periodic(
          const Duration(seconds: 5),
          (_) => _refreshUnreadMessageCount(),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Exception: ', '');
          _loading = false;
        });
      }
    }
  }

  bool _can(String key) =>
      _permissions['full_access'] == true || _permissions[key] == true;

  Color _sectionAccent(String title) => switch (title) {
    'Accounts' => const Color(0xFF4F8DF7),
    'Services' => const Color(0xFF8B6CF6),
    'DNS' => const Color(0xFF20A6A6),
    'Tickets' => const Color(0xFFE59A3A),
    'Store' => const Color(0xFF9B6BFF),
    'Payments' => const Color(0xFF16A6A1),
    'Orders' => const Color(0xFFE58A42),
    'VCoin Management' => const Color(0xFFD7A93A),
    'Plans' => const Color(0xFF4C9B78),
    'Gift Cards' => const Color(0xFFDB6A9B),
    'Promo Codes' => const Color(0xFFDA7653),
    _ => const Color(0xFF8B5CF6),
  };

  List<_AdminSection> _buildSections() {
    final sections = <_AdminSection>[];
    if (_can('manage_accounts')) {
      sections.add(_AdminSection(
        'Accounts', 'General', Symbols.group_rounded,
        const AdminUsersPage(showAppBar: false),
      ));
    }
    if (_can('manage_services')) {
      sections.add(_AdminSection(
        'Services', 'Management', Symbols.settings_suggest_rounded,
        const AdminServicesPage(),
      ));
    }
    if (_can('manage_dns')) {
      sections.add(_AdminSection(
        'DNS', 'Management', Symbols.dns_rounded,
        const AdminDnsPage(),
      ));
    }
    if (_can('manage_tickets')) {
      sections.add(_AdminSection(
        'Tickets', 'Management', Symbols.confirmation_number_rounded,
        const AdminTicketsPage(),
        badgeCount: _unreadMessageCount,
      ));
    }
    if (_can('manage_store')) sections.add(_AdminSection('Store', 'Store & Finance', Symbols.storefront_rounded,
      const AdminCommercePage(section: 'Store')));
    if (_can('manage_payments')) sections.add(_AdminSection('Payments', 'Store & Finance', Symbols.payments_rounded,
      const AdminCommercePage(section: 'Payments')));
    if (_can('manage_orders')) sections.add(_AdminSection('Orders', 'Store & Finance', Symbols.receipt_long_rounded,
      const AdminCommercePage(section: 'Orders')));
    if (_can('manage_wallet')) sections.add(_AdminSection('VCoin Management', 'Store & Finance', Symbols.toll_rounded,
      const AdminCommercePage(section: 'VCoin Management')));
    if (_can('manage_subscriptions')) sections.add(_AdminSection('Plans', 'Store & Finance', Symbols.card_membership_rounded,
      const AdminCommercePage(section: 'Plans')));
    if (_can('manage_store')) sections.add(_AdminSection('Gift Cards', 'Store & Finance', Symbols.card_giftcard_rounded,
      const AdminCodeManagementPage(kind: 'Gift Cards')));
    if (_can('manage_store')) sections.add(_AdminSection('Promo Codes', 'Store & Finance', Symbols.local_offer_rounded,
      const AdminCodeManagementPage(kind: 'Promo Codes')));
    return sections;
  }

  void _selectSection(int index, {bool closeDrawer = false}) {
    setState(() => _selectedIndex = index);
    if (closeDrawer && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Widget _buildNavigationPanel(List<_AdminSection> sections, {required bool compact}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final query = _searchQuery.trim().toLowerCase();
    final groups = <String, List<int>>{};
    for (var i = 0; i < sections.length; i++) {
      final section = sections[i];
      if (query.isNotEmpty &&
          !section.title.toLowerCase().contains(query) &&
          !section.group.toLowerCase().contains(query)) {
        continue;
      }
      groups.putIfAbsent(section.group, () => []).add(i);
    }

    return Container(
      width: compact ? null : 286,
      decoration: BoxDecoration(
        color: theme.brightness == Brightness.dark
            ? const Color(0xFF111019)
            : scheme.surface,
        border: compact
            ? null
            : Border(right: BorderSide(color: scheme.outlineVariant.withValues(alpha: .45))),
      ),
      child: SafeArea(
        top: compact,
        bottom: compact,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 18, 18),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: const LinearGradient(
                        colors: [Color(0xFF8B5CF6), Color(0xFF5B21B6)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: const Icon(Symbols.admin_panel_settings_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('VOIDCORE', style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w900, letterSpacing: 1.1)),
                        Text('ADMIN CONSOLE', style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant, letterSpacing: 1.5)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: TextField(
                onChanged: (value) => setState(() => _searchQuery = value),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search menu...',
                  prefixIcon: const Icon(Symbols.search_rounded, size: 20),
                  isDense: true,
                  filled: true,
                  fillColor: scheme.surfaceContainerHighest.withValues(alpha: .55),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 13),
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: groups.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          query.isEmpty
                              ? 'No sections are available for your permissions.'
                              : 'No matching sections found.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(10, 12, 10, 18),
                      children: [
                        for (final entry in groups.entries) ...[
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => setState(() {
                              if (_expandedGroups.contains(entry.key)) {
                                _expandedGroups.remove(entry.key);
                              } else {
                                _expandedGroups.add(entry.key);
                              }
                            }),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(10, 12, 8, 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(entry.key.toUpperCase(),
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.15)),
                                  ),
                                  Icon(
                                    _expandedGroups.contains(entry.key)
                                        ? Symbols.keyboard_arrow_up_rounded
                                        : Symbols.keyboard_arrow_down_rounded,
                                    size: 19, color: scheme.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (query.isNotEmpty || _expandedGroups.contains(entry.key))
                            ...entry.value.map((index) {
                              final section = sections[index];
                              final selected = index == _selectedIndex;
                              final accent = _sectionAccent(section.title);
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Material(
                                  color: selected
                                      ? accent.withValues(alpha: .13)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(13),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(13),
                                    onTap: () => _selectSection(index, closeDrawer: compact),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
                                      child: Row(
                                        children: [
                                          Container(
                                            width:36,height:36,
                                            decoration:BoxDecoration(color:accent.withValues(alpha:selected ? .19 : .11),borderRadius:BorderRadius.circular(12)),
                                            alignment:Alignment.center,
                                            child:Icon(section.icon,size:20,color:accent),
                                          ),
                                          const SizedBox(width: 13),
                                          Expanded(
                                            child: Text(section.title,
                                              style: theme.textTheme.bodyMedium?.copyWith(
                                                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                                                color: selected ? accent : scheme.onSurface)),
                                          ),
                                          if (section.badgeCount > 0)
                                            Container(
                                              constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: Colors.red.shade600,
                                                borderRadius: BorderRadius.circular(20),
                                              ),
                                              alignment: Alignment.center,
                                              child: Text(
                                                section.badgeCount > 99 ? '99+' : section.badgeCount.toString(),
                                                style: const TextStyle(
                                                  color: Colors.white, fontSize: 10,
                                                  fontWeight: FontWeight.w900),
                                              ),
                                            ),
                                          if (selected) ...[
                                            const SizedBox(width: 7),
                                            Container(
                                              width: 5, height: 22,
                                              decoration: BoxDecoration(
                                                color: accent,
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 13, 18, 15),
              child: Row(
                children: [
                  Icon(Symbols.shield_lock_rounded, size: 16, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('Secure administration',
                      style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ),
                  Text('VOIDCORE', style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.primary, fontWeight: FontWeight.w900)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_error != null || !_can('show_admin_panel')) {
      return Scaffold(
        appBar: AppBar(title: const Text('VOIDCORE Admin')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Symbols.lock_rounded, size: 44),
              const SizedBox(height: 12),
              Text(_error ?? 'You do not have permission to access the admin panel.',
                textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  setState(() { _loading = true; _error = null; });
                  _loadAccess();
                },
                icon: const Icon(Symbols.refresh_rounded),
                label: const Text('Try again'),
              ),
            ]),
          ),
        ),
      );
    }

    final sections = _buildSections();
    if (sections.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('VOIDCORE Admin')),
        body: const Center(child: Text('No admin sections have been assigned to your account.')),
      );
    }

    final safeIndex = _selectedIndex.clamp(0, sections.length - 1).toInt();
    final selected = sections[safeIndex];
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= 900;
        return Scaffold(
          appBar: AppBar(
            title: Text(selected.title == 'Accounts' ? 'Admin Dashboard' : selected.title),
            centerTitle: false,
            leading: desktop
                ? null
                : Builder(
                    builder: (context) => IconButton(
                      tooltip: 'Open admin navigation',
                      icon: const Icon(Symbols.menu_rounded),
                      onPressed: () => Scaffold.of(context).openDrawer(),
                    ),
                  ),
          ),
          drawer: desktop
              ? null
              : Drawer(
                  width: 310,
                  backgroundColor: Theme.of(context).colorScheme.surface,
                  child: _buildNavigationPanel(sections, compact: true),
                ),
          body: Row(
            children: [
              if (desktop) _buildNavigationPanel(sections, compact: false),
              Expanded(
                child: KeyedSubtree(
                  key: ValueKey(selected.title),
                  child: selected.page,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AdminSection {
  final String title;
  final String group;
  final IconData icon;
  final Widget page;
  final int badgeCount;

  const _AdminSection(
    this.title,
    this.group,
    this.icon,
    this.page, {
    this.badgeCount = 0,
  });
}
