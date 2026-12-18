import 'package:flutter/material.dart';

void main() => runApp(const VoidCoreApp());

const _background = Color(0xFF0B0911);
const _panel = Color(0xFF171321);
const _purple = Color(0xFF9B5CFF);
const _muted = Color(0xFFAAA2B8);

class VoidCoreApp extends StatelessWidget {
  const VoidCoreApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VOIDCORE',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: _background,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _purple,
          brightness: Brightness.dark,
          surface: _panel,
        ),
        useMaterial3: true,
        fontFamily: 'Segoe UI',
      ),
      home: const DesktopHome(),
    );
  }
}

class DesktopHome extends StatefulWidget {
  const DesktopHome({super.key});

  @override
  State<DesktopHome> createState() => _DesktopHomeState();
}

class _DesktopHomeState extends State<DesktopHome> {
  int selected = 0;
  static const sections = [
    ('Overview', Icons.dashboard_rounded),
    ('V2RayNG', Icons.hub_rounded),
    ('DNS Changer', Icons.dns_rounded),
    ('IP Changer', Icons.public_rounded),
    ('Connection tools', Icons.network_check_rounded),
    ('Settings', Icons.settings_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          Container(
            width: 246,
            color: const Color(0xFF120F1A),
            padding: const EdgeInsets.fromLTRB(18, 28, 14, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('VOIDCORE', style: TextStyle(
                  color: Color(0xFFD7BFFF), fontSize: 25,
                  fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                const SizedBox(height: 4),
                const Text('WINDOWS CLIENT', style: TextStyle(
                  color: _muted, fontSize: 10, letterSpacing: 2)),
                const SizedBox(height: 34),
                for (var i = 0; i < sections.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                      selected: selected == i,
                      selectedTileColor: const Color(0xFF302044),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                      leading: Icon(sections[i].$2,
                        color: selected == i ? const Color(0xFFD7BFFF) : _muted),
                      title: Text(sections[i].$1,
                        style: TextStyle(fontSize: 13,
                          color: selected == i ? Colors.white : _muted,
                          fontWeight: selected == i ? FontWeight.w600 : FontWeight.normal)),
                      onTap: () => setState(() => selected = i),
                    ),
                    ),
                  ),
                const Spacer(),
                const Text('VOIDCORE · Windows 2.3.3',
                  style: TextStyle(color: _muted, fontSize: 10)),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(34),
              child: _page(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _page() {
    final title = sections[selected].$1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(
          fontSize: 28, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        const Text('A unified VOIDCORE experience for Windows.',
          style: TextStyle(color: _muted)),
        const SizedBox(height: 28),
        if (selected == 0) _overview() else _featurePage(title),
      ],
    );
  }

  Widget _overview() => Expanded(
    child: SingleChildScrollView(
      child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            color: _panel,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0xFF342744)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(children: [
                Icon(Icons.shield_outlined, color: Color(0xFFFFC56E)),
                SizedBox(width: 10),
                Text('WINDOWS VPN ENGINE PENDING',
                  style: TextStyle(color: Color(0xFFFFC56E),
                    fontWeight: FontWeight.bold, letterSpacing: 1)),
              ]),
              const SizedBox(height: 18),
              const Text('Your desktop workspace is ready.',
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              const Text(
                'The Flutter Windows interface is in place. VPN connection, '
                'DNS changes and traffic statistics will remain unavailable '
                'until their Windows-native services are integrated and tested. '
                'VOIDCORE will not show a false connected state.',
                style: TextStyle(color: _muted, height: 1.6)),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: null,
                icon: const Icon(Icons.power_settings_new),
                label: const Text('Connect'),
              ),
            ],
          ),
        ),
      ),
      ),
    ),
  );

  Widget _featurePage(String title) => Expanded(
    child: Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 650),
        padding: const EdgeInsets.all(26),
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF342744)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.construction_rounded, size: 38, color: _purple),
          const SizedBox(height: 14),
          Text('$title integration is pending',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          const Text(
            'This section is part of the Windows Flutter client. '
            'It will be enabled after its Windows-native backend is implemented.',
            textAlign: TextAlign.center,
            style: TextStyle(color: _muted, height: 1.5)),
        ]),
      ),
    ),
  );
}
