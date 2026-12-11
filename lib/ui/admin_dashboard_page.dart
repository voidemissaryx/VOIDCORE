import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'admin_users_page.dart';
import 'admin_services_page.dart';
import 'admin_dns_page.dart';

class AdminDashboardPage extends StatelessWidget {
  const AdminDashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('VOIDCORE Admin'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(icon: Icon(Symbols.settings_suggest_rounded), text: 'Services'),
              Tab(icon: Icon(Symbols.dns_rounded), text: 'DNS'),
              Tab(icon: Icon(Symbols.group_rounded), text: 'Accounts'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            AdminServicesPage(),
            AdminDnsPage(),
            AdminUsersPage(showAppBar: false),
          ],
        ),
      ),
    );
  }
}
