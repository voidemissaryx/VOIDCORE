import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

class MyPaymentsPage extends StatelessWidget {
  const MyPaymentsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(appBar: AppBar(title: const Text('My Payments')),
      body: Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 76, height: 76, decoration: BoxDecoration(color: scheme.primary.withValues(alpha: .14), borderRadius: BorderRadius.circular(24)),
          child: Icon(Symbols.receipt_long_rounded, size: 38, color: scheme.primary)),
        const SizedBox(height: 18),
        Text('Payment History', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text('Your payment records will appear here. Only payments belonging to your signed-in account should be shown.',
          textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5)),
        const SizedBox(height: 16),
        Container(padding: const EdgeInsets.all(13), decoration: BoxDecoration(color: scheme.surfaceContainerHighest.withValues(alpha: .55), borderRadius: BorderRadius.circular(13)),
          child: const Row(children: [Icon(Symbols.info_outline_rounded, size: 20), SizedBox(width: 10),
            Expanded(child: Text('Payment history is not connected yet. Backend access is required to load your private payment records.'))])),
      ]))));
  }
}
