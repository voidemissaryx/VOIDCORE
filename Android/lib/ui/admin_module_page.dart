import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

class AdminModulePage extends StatelessWidget {
  final String title;
  final String description;
  final IconData icon;
  const AdminModulePage({super.key, required this.title, required this.description, required this.icon});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Padding(padding: const EdgeInsets.all(24), child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          Container(width: 76, height: 76,
            decoration: BoxDecoration(color: scheme.primary.withValues(alpha: .14), borderRadius: BorderRadius.circular(24)),
            child: Icon(icon, size: 38, color: scheme.primary)),
          const SizedBox(height: 20),
          Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(description, textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5)),
          const SizedBox(height: 18),
          Container(padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: scheme.surfaceContainerHighest.withValues(alpha: .55), borderRadius: BorderRadius.circular(14),
              border: Border.all(color: scheme.outlineVariant.withValues(alpha: .5))),
            child: const Row(children: [
              Icon(Symbols.info_outline_rounded, size: 20), SizedBox(width: 10),
              Expanded(child: Text('The Android screen is ready. Live records and management actions require the approved backend connection.')),
            ])),
        ],
      )),
    ));
  }
}
