import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/voidcore_auth.dart';
import 'admin_users_page.dart';
import 'admin_services_page.dart';
import 'admin_dns_page.dart';

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _permissions = {};

  @override
  void initState() {
    super.initState();
    _loadAccess();
  }

  Future<void> _loadAccess() async {
    try {
      final result = await VoidcoreAuthService().adminRequest({'action': 'my-access'});
      final value = result['permissions'];
      if (!mounted) return;
      setState(() {
        _permissions = value is Map ? Map<String, dynamic>.from(value) : {};
        _loading = false;
      });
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

    final tabs = <_AdminTab>[];
    if (_can('manage_services')) {
      tabs.add(_AdminTab('Services', const Icon(Symbols.settings_suggest_rounded), const AdminServicesPage()));
    }
    if (_can('manage_dns')) {
      tabs.add(_AdminTab('DNS', const Icon(Symbols.dns_rounded), const AdminDnsPage()));
    }
    if (_can('manage_accounts')) {
      tabs.add(_AdminTab('Accounts', const Icon(Symbols.group_rounded), const AdminUsersPage(showAppBar: false)));
    }

    if (tabs.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('VOIDCORE Admin')),
        body: const Center(child: Text('No admin sections have been assigned to your account.')),
      );
    }

    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('VOIDCORE Admin'),
          bottom: TabBar(
            isScrollable: true,
            tabs: [for (final tab in tabs) Tab(icon: tab.icon, text: tab.title)],
          ),
        ),
        body: TabBarView(children: [for (final tab in tabs) tab.page]),
      ),
    );
  }
}

class _AdminTab {
  final String title;
  final Widget icon;
  final Widget page;
  const _AdminTab(this.title, this.icon, this.page);
}
