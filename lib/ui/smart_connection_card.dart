import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../state/app_state.dart';
import 'theme.dart';

class SmartConnectionCard extends StatelessWidget {
  const SmartConnectionCard({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final texts = state.appearanceFor('home')['texts'] as Map? ?? const {};
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      color: scheme.surfaceContainer,
      elevation: 0,
      shape: roundedShape(kCardRadius, side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .7))),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Symbols.bolt_rounded, color: scheme.primary),
            const SizedBox(width: 8),
            Expanded(child: Text((texts['smartTitle'] ?? 'VOIDCORE Smart Connect').toString(), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
            if (state.smartConnecting || state.v2raySmartConnecting) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          ]),
          const SizedBox(height: 6),
          Text(
            (texts['smartDescription'] ?? 'Test the available VOIDCORE connection methods, compare their real tunnel performance, and reconnect using the best result.').toString(),
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (state.smartConnectionStatus != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
              child: Text(state.smartConnectionStatus!, style: theme.textTheme.bodyMedium),
            ),
          ],
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: state.smartConnecting || state.v2raySmartConnecting || state.isBusy || state.availableModes.isEmpty ? null : () => state.smartConnect(),
                icon: const Icon(Symbols.speed_rounded),
                label: Text((texts['smartButton'] ?? 'Smart Connect').toString()),
              ),
            ),
            if (state.smartConnecting) ...[
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: state.cancelSmartConnect,
                icon: const Icon(Symbols.close_rounded),
                label: const Text('Cancel'),
              ),
            ],
          ]),
          const SizedBox(height: 8),
          Text(
            (texts['smartFootnote'] ?? 'VOIDCORE tests each available connection method using a real tunnel, then selects the best measured result.').toString(),
            style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ]),
      ),
    );
  }
}
