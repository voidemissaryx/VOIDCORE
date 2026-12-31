import 'package:flutter/material.dart';
import 'commerce_pages.dart';

class MyPaymentsPage extends StatefulWidget {
  const MyPaymentsPage({super.key});
  @override
  State<MyPaymentsPage> createState() => _MyPaymentsPageState();
}

class _MyPaymentsPageState extends State<MyPaymentsPage> {
  List<Map<String, dynamic>> payments = [];
  bool loading = true;
  String? loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      loading = true;
      loadError = null;
    });
    try {
      // The authenticated Edge Function already scopes this query to the
      // current user's ID, so the client does not need a second local filter.
      final values = await CommerceLocalStore.records(
        CommerceLocalStore.paymentsKey,
      );
      if (mounted) setState(() => payments = values);
    } catch (error) {
      if (mounted) {
        setState(() {
          loadError = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String _money(dynamic value) {
    final amount = (value as num?)?.toInt() ?? 0;
    return '${amount.toString().replaceAllMapped(
      RegExp(r'\\B(?=(\\d{3})+(?!\\d))'),
      (_) => ',',
    )} T';
  }

  String _date(dynamic value) {
    final parsed = DateTime.tryParse((value ?? '').toString());
    if (parsed == null) return 'Date unavailable';
    final local = parsed.toLocal();
    final date = '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
    final time = '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    return '$date · $time';
  }

  Color _statusColor(BuildContext context, String status) {
    final value = status.toLowerCase();
    if (value.contains('paid') || value.contains('completed') || value.contains('approved')) {
      return const Color(0xFF36B37E);
    }
    if (value.contains('reject') || value.contains('fail') || value.contains('cancel')) {
      return Theme.of(context).colorScheme.error;
    }
    return const Color(0xFFE0A23B);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Payments'),
        actions: [
          IconButton(
            tooltip: 'Refresh payments',
            onPressed: loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : loadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.cloud_off_rounded, size: 48, color: scheme.error),
                        const SizedBox(height: 14),
                        Text(
                          'Could not load payments',
                          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        const SizedBox(height: 8),
                        Text(loadError!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Try again'),
                        ),
                      ],
                    ),
                  ),
                )
              : payments.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.receipt_long_rounded, size: 56, color: scheme.primary),
                            const SizedBox(height: 16),
                            Text(
                              'No payments yet',
                              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Your payment transactions will appear here after you place an order.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 16),
                            OutlinedButton.icon(
                              onPressed: _load,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Refresh'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          Text(
                            '${payments.length} transaction${payments.length == 1 ? '' : 's'}',
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 10),
                          for (final item in payments)
                            Card(
                              margin: const EdgeInsets.only(bottom: 12),
                              clipBehavior: Clip.antiAlias,
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 42,
                                          height: 42,
                                          decoration: BoxDecoration(
                                            color: scheme.primary.withValues(alpha: .12),
                                            borderRadius: BorderRadius.circular(13),
                                          ),
                                          child: Icon(Icons.payments_rounded, color: scheme.primary),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            (item['product'] ?? 'Payment').toString(),
                                            style: const TextStyle(fontWeight: FontWeight.w800),
                                          ),
                                        ),
                                        Text(
                                          _money(item['price']),
                                          style: const TextStyle(fontWeight: FontWeight.w900),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                          decoration: BoxDecoration(
                                            color: _statusColor(context, (item['status'] ?? '').toString()).withValues(alpha: .13),
                                            borderRadius: BorderRadius.circular(20),
                                          ),
                                          child: Text(
                                            (item['status'] ?? 'Unknown').toString(),
                                            style: TextStyle(
                                              color: _statusColor(context, (item['status'] ?? '').toString()),
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          (item['paymentMethod'] ?? 'Payment method unavailable').toString(),
                                          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      _date(item['createdAt']),
                                      style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
                                    ),
                                    if ((item['paymentReference'] ?? '').toString().isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      SelectableText(
                                        'Reference: ${item['paymentReference']}',
                                        style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
    );
  }
}
