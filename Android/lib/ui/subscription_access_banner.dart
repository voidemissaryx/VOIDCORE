import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/monetization_service.dart';

/// Displays a Store call-to-action when the server reports that VOIDCORE access is paused.
class SubscriptionAccessBanner extends StatefulWidget {
  final VoidCallback onOpenStore;

  const SubscriptionAccessBanner({super.key, required this.onOpenStore});

  @override
  State<SubscriptionAccessBanner> createState() => _SubscriptionAccessBannerState();
}

class _SubscriptionAccessBannerState extends State<SubscriptionAccessBanner> {
  final _service = MonetizationService();
  Map<String, dynamic>? _access;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final result = await _service.getVpnAccess();
      if (mounted) setState(() => _access = result);
    } catch (_) {
      // Keep the home screen unobstructed when the user is signed out or offline.
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = _access;
    if (access == null || access['access_allowed'] != false) {
      return const SizedBox.shrink();
    }

    final expiredToday = access['subscription_expired_today'] == true;
    final freeTier = access['tier_key'] == 'free';
    final title = expiredToday
        ? 'Paid subscription expired'
        : freeTier
            ? 'Your daily subscription has ended'
            : 'Daily data quota reached';
    final description = expiredToday
        ? 'Your account is now on Free with 0 GB for the rest of today. Free access starts at 00:00 Iran time.'
        : freeTier
            ? 'Your free daily data is used up. Buy a subscription from the Store or wait until 00:00 Iran time.'
            : 'Your paid plan remains active. Your daily data quota resets at 00:00 Iran time.';

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Symbols.info_rounded, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
            ]),
            const SizedBox(height: 8),
            Text(description, style: Theme.of(context).textTheme.bodyMedium),
            if (expiredToday || freeTier) ...[
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.icon(
                  onPressed: widget.onOpenStore,
                  icon: const Icon(Symbols.storefront_rounded),
                  label: const Text('Store'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
