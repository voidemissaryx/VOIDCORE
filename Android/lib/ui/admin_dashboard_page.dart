import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/voidcore_auth.dart';
import '../services/ticket_service.dart';
import 'admin_users_page.dart';
import 'admin_services_page.dart';
import 'admin_dns_page.dart';
import 'tickets_page.dart';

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

  Widget _ticketDestinationIcon(IconData icon, {bool selected = false}) {
    final base = Icon(icon, fill: selected ? 1 : 0);
    if (_unreadMessageCount <= 0) return base;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        base,
        Positioned(
          right: -9,
          top: -7,
          child: Container(
            constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Text(
              _unreadMessageCount > 99 ? '99+' : '$_unreadMessageCount',
              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _loadAccess() async {
    try {
      final result = await VoidcoreAuthService().adminRequest({'action': 'my-access'});
      final value = result['permissions'];
      if (!mounted) return;
      setState(() {
        _permissions = value is Map ? Map<String, dynamic>.from(value) : {};
        _loading = false;
        _selectedIndex = 0;
      });
      if (_can('manage_tickets')) {
        _refreshUnreadMessageCount();
        _unreadRefreshTimer?.cancel();
        _unreadRefreshTimer = Timer.periodic(
          const Duration(seconds: 3),
          (_) => _refreshUnreadMessageCount(),
        );
      }
    } catch (error) {
      if (mounted) setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  bool _can(String key) =>
      _permissions['full_access'] == true || _permissions[key] == true;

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
              Text(_error ?? 'You do not have permission to access the admin panel.', textAlign: TextAlign.center),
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

    // Keep a predictable order and use a fixed bottom navigation bar so
    // the three destinations never squeeze into or overlap each other.
    final sections = <_AdminSection>[];
    if (_can('manage_services')) {
      sections.add(_AdminSection(
        'Services',
        Symbols.settings_suggest_rounded,
        const AdminServicesPage(),
      ));
    }
    if (_can('manage_dns')) {
      sections.add(_AdminSection(
        'DNS',
        Symbols.dns_rounded,
        const AdminDnsPage(),
      ));
    }
    if (_can('manage_tickets')) {
      sections.add(_AdminSection(
        'Tickets',
        Symbols.confirmation_number_rounded,
        const AdminTicketsPage(),
      ));
    }
    if (_can('manage_accounts')) {
      sections.add(_AdminSection(
        'Accounts',
        Symbols.group_rounded,
        const AdminUsersPage(showAppBar: false),
      ));
    }

    if (sections.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('VOIDCORE Admin')),
        body: const Center(child: Text('No admin sections have been assigned to your account.')),
      );
    }

    final safeIndex = _selectedIndex.clamp(0, sections.length - 1).toInt();
    return Scaffold(
      appBar: AppBar(
        title: const Text('VOIDCORE Admin'),
        centerTitle: false,
      ),
      body: IndexedStack(
        index: safeIndex,
        children: [for (final section in sections) section.page],
      ),
      bottomNavigationBar: sections.length > 1
          ? NavigationBar(
              selectedIndex: safeIndex,
              onDestinationSelected: (index) => setState(() => _selectedIndex = index),
              destinations: [
                for (final section in sections)
                  NavigationDestination(
                    icon: section.title == 'Tickets'
                        ? _ticketDestinationIcon(section.icon)
                        : Icon(section.icon),
                    selectedIcon: section.title == 'Tickets'
                        ? _ticketDestinationIcon(section.icon, selected: true)
                        : Icon(section.icon, fill: 1),
                    label: section.title,
                  ),
              ],
            )
          : null,
    );
  }
}

class _AdminSection {
  final String title;
  final IconData icon;
  final Widget page;

  const _AdminSection(this.title, this.icon, this.page);
}
