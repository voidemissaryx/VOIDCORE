import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/monetization_service.dart';
import '../services/voidcore_auth.dart';
import 'app_motion.dart';

class StorePage extends StatefulWidget {
  const StorePage({super.key});
  @override
  State<StorePage> createState() => _StorePageState();
}

class _StorePageState extends State<StorePage> {
  final _service = MonetizationService();
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Map<String, dynamic> _data = {};
  String? _selectedCategoryId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final data = await _service.loadStore();
      if (mounted) setState(() { _data = data; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _loading = false; });
    }
  }

  List<Map<String, dynamic>> get _plans => (_data['plans'] as List? ?? const []).whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e)).toList();
  List<Map<String, dynamic>> get _packages => (_data['packages'] as List? ?? const []).whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e)).toList();
  List<Map<String, dynamic>> get _methods => (_data['payment_methods'] as List? ?? const []).whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e)).toList();
  List<Map<String, dynamic>> get _categories => (_data['categories'] as List? ?? const []).whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e)).toList();
  List<Map<String, dynamic>> get _visiblePlans => _plans.where((p) => _selectedCategoryId == null || p['category_id']?.toString() == _selectedCategoryId).toList();
  List<Map<String, dynamic>> get _visiblePackages => _packages.where((p) => _selectedCategoryId == null || p['category_id']?.toString() == _selectedCategoryId).toList();

  String _cash(dynamic value) {
    final n = (value as num?)?.toDouble() ?? 0;
    return '${n.toStringAsFixed(n == n.roundToDouble() ? 0 : 2)}';
  }

  Future<void> _buyWithVcoins(Map<String, dynamic> plan) async {
    if (_busy) return;
    final promo = await _askPromo(itemType: 'subscription', itemId: plan['id'].toString(), paymentMethod: 'vcoin', baseAmount: (plan['price_vcoin'] as num?)?.toDouble() ?? 0, currencyLabel: 'VCoin');
    if (promo == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await _service.buySubscriptionWithVcoins(plan['id'].toString(), promoCode: promo.isEmpty ? null : promo);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Subscription activated successfully.')));
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _buyWithCash({
    required String itemType,
    required String itemId,
  }) async {
    if (_busy) return;
    if (_methods.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Manual cash payment is not available yet.')));
      return;
    }
    final method = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
          children: [
            Text('Choose payment method', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            for (final m in _methods)
              Card(
                child: ListTile(
                  leading: CircleAvatar(backgroundColor: _parseColor(m['card_color']?.toString()), child: const Icon(Symbols.credit_card_rounded, color: Colors.white)),
                  title: Text((m['display_name'] ?? m['bank_name'] ?? 'Bank card').toString()),
                  subtitle: Text('${m['card_number']}\n${m['cardholder_name']}${(m['instructions'] ?? '').toString().isEmpty ? '' : '\n${m['instructions']}'}', maxLines: 4),
                  isThreeLine: true,
                  onTap: () => Navigator.pop(context, m),
                ),
              ),
          ],
        ),
      ),
    );
    if (method == null || !mounted) return;
    final baseAmount = _cashPriceFor(itemType, itemId);
    final promo = await _askPromo(itemType: itemType, itemId: itemId, paymentMethod: 'cash', baseAmount: baseAmount, currencyLabel: 'cash');
    if (promo == null || !mounted) return;

    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
    );
    if (file == null) return;
    final fileBytes = await file.readAsBytes();
    final extension = (file.extension ?? '').toLowerCase();
    final mime = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'pdf' => 'application/pdf',
      _ => 'application/octet-stream',
    };
    setState(() => _busy = true);
    try {
      final user = await VoidcoreAuthService().currentUser();
      final userId = user?['id']?.toString();
      if (userId == null || userId.isEmpty || user?['_offline_session'] == true) {
        throw Exception('Sign in again before submitting a payment.');
      }
      final order = await _service.createCashOrder(
        itemType: itemType,
        itemId: itemId,
        paymentMethodId: method['id'].toString(),
        promoCode: promo.isEmpty ? null : promo,
      );
      final orderId = order['order_id']?.toString();
      if (orderId == null || orderId.isEmpty) throw Exception('The order was created but its ID was not returned.');
      await _service.uploadReceipt(
        orderId: orderId,
        userId: userId,
        fileName: file.name,
        bytes: fileBytes,
        mimeType: mime,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Receipt submitted. Your order is waiting for admin review.')));
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }


  double _cashPriceFor(String itemType, String itemId) {
    final items = itemType == 'subscription' ? _plans : _packages;
    for (final item in items) {
      if (item['id']?.toString() == itemId) return (item['price_cash'] as num?)?.toDouble() ?? 0;
    }
    return 0;
  }

  Future<String?> _askPromo({
    required String itemType,
    required String itemId,
    required String paymentMethod,
    required double baseAmount,
    required String currencyLabel,
  }) async {
    final code = TextEditingController();
    Map<String,dynamic>? quote;
    String? error;
    bool checking = false;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx,setDialog) => AlertDialog(
        title: const Text('Final checkout'),
        content: Column(mainAxisSize: MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          TextField(controller:code,textCapitalization:TextCapitalization.characters,
            onChanged:(_) => setDialog(() { quote=null; error=null; }),
            decoration:const InputDecoration(labelText:'Promo code',hintText:'Enter code')),
          const SizedBox(height:8),
          Align(alignment:Alignment.centerRight,child:TextButton.icon(
            onPressed:checking?null:() async {
              setDialog(() { checking=true; error=null; quote=null; });
              try {
                final result=await _service.validatePromoCode(itemType:itemType,itemId:itemId,paymentMethod:paymentMethod,code:code.text.trim());
                setDialog(() { quote=result; checking=false; });
              } catch(e) {
                setDialog(() { error=e.toString().replaceFirst('Exception: ',''); checking=false; });
              }
            },
            icon:const Icon(Symbols.local_offer_rounded),label:const Text('Apply code'),
          )),
          if(checking) const LinearProgressIndicator(),
          if(error!=null) Text(error!,style:TextStyle(color:Theme.of(ctx).colorScheme.error)),
          const Divider(),
          _priceRow(ctx,'Original price',baseAmount,currencyLabel),
          if(quote!=null) _priceRow(ctx,'Discount',-((quote!['discount_amount'] as num?)?.toDouble()??0),currencyLabel),
          _priceRow(ctx,'Final price',quote==null?baseAmount:((quote!['final_amount'] as num?)?.toDouble()??baseAmount),currencyLabel,bold:true),
        ]),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,null),child:const Text('Cancel')),
          FilledButton(
            onPressed:checking || (code.text.trim().isNotEmpty && quote==null) ? null : ()=>Navigator.pop(ctx,quote==null?'':code.text.trim().toUpperCase()),
            child:const Text('Continue'),
          ),
        ],
      )),
    );
  }

  Widget _priceRow(BuildContext context,String label,double amount,String currency,{bool bold=false}) =>
    Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Row(children:[
      Expanded(child:Text(label,style:TextStyle(fontWeight:bold?FontWeight.w800:FontWeight.normal))),
      Text('${amount<0?'-':''}${_cash(amount.abs())} $currency',style:TextStyle(fontWeight:bold?FontWeight.w800:FontWeight.normal)),
    ]));

  Color _parseColor(String? value) {
    final raw = (value ?? '').replaceFirst('#', '');
    final parsed = int.tryParse(raw, radix: 16);
    return parsed == null ? const Color(0xff39304f) : Color(0xff000000 | parsed);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Symbols.storefront_rounded, size: 44),
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: _load, icon: const Icon(Symbols.refresh_rounded), label: const Text('Retry')),
        ]),
      ));
    }
    final balance = (_data['balance'] as num?)?.toInt() ?? 0;
    final active = (_data['subscriptions'] as List? ?? const []);
    return Stack(children: [
      RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: _staggeredChildren([
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [theme.colorScheme.primary.withValues(alpha: .28), theme.colorScheme.surfaceContainerHigh]),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: theme.colorScheme.primary.withValues(alpha: .25)),
              ),
              child: Row(children: [
                const Icon(Symbols.toll_rounded, size: 34),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('VCoin Wallet', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  Text('$balance VCoins', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                ])),
                IconButton(tooltip: 'Refresh wallet', onPressed: _load, icon: const Icon(Symbols.refresh_rounded)),
              ]),
            ),
            const SizedBox(height: 14),
            _sectionTitle(context, 'Your subscription', Symbols.workspace_premium_rounded),
            if (active.isEmpty)
              _infoCard(context, 'VOIDCORE Free', '2 GB daily quota · resets at 00:00 Tehran time', Symbols.shield_rounded)
            else
              ...active.whereType<Map>().map((raw) {
                final s = Map<String, dynamic>.from(raw);
                final plan = s['subscription_plans'] is Map ? Map<String, dynamic>.from(s['subscription_plans']) : <String, dynamic>{};
                final expiry = DateTime.tryParse(s['expires_at']?.toString() ?? '');
                return _infoCard(context, (plan['name'] ?? 'Active subscription').toString(),
                  '${s['is_unlimited_override'] == true ? 'Unlimited daily data' : '${((plan['daily_quota_bytes'] as num?)?.toInt() ?? 0) ~/ 1000000000} GB daily'} · Expires ${expiry?.toLocal().toString().split('.').first ?? '—'}',
                  Symbols.workspace_premium_rounded);
              }),
            const SizedBox(height: 20),
            _infoCard(context, 'Daily quota status', 'Free: 2 GB · Plus: 50 GB · Pro: 150 GB per day. Unlimited access can be granted by an administrator. Trusted VPN traffic enforcement is not active yet.', Symbols.info_rounded),
            const SizedBox(height: 18),
            _sectionTitle(context, 'VOIDCORE Plus & Pro', Symbols.workspace_premium_rounded),
            const Text('Choose a subscription duration. Daily quota resets at midnight in Iran and unused data does not roll over.'),
            if (_categories.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ChoiceChip(label: const Text('All'), selected: _selectedCategoryId == null, onSelected: (_) => setState(() => _selectedCategoryId = null)),
                for (final category in _categories)
                  ChoiceChip(label: Text(category['name'].toString()), selected: _selectedCategoryId == category['id'].toString(), onSelected: (_) => setState(() => _selectedCategoryId = category['id'].toString())),
              ]),
            ],
            const SizedBox(height: 10),
            for (final plan in _visiblePlans) _planCard(plan),
            const SizedBox(height: 20),
            _sectionTitle(context, 'VCoin Packages', Symbols.toll_rounded),
            if (_visiblePackages.isEmpty)
              _infoCard(context, 'Coming soon', 'VCoin packages will appear here when enabled by an administrator.', Symbols.card_giftcard_rounded)
            else
              for (final pack in _visiblePackages) _packageCard(pack),
            const SizedBox(height: 20),
            _sectionTitle(context, 'Recent Orders', Symbols.receipt_long_rounded),
            for (final raw in (_data['orders'] as List? ?? const []).take(8).whereType<Map>())
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Symbols.receipt_long_rounded),
                title: Text((raw['item_type'] ?? 'Order').toString().replaceAll('_', ' ')),
                subtitle: Text('${raw['created_at'] ?? ''}'.replaceFirst('T', ' ').split('.').first),
                trailing: _statusChip((raw['status'] ?? 'pending').toString()),
              ),
            const SizedBox(height: 20),
            _sectionTitle(context, 'Notifications', Symbols.notifications_rounded),
            for (final raw in (_data['notifications'] as List? ?? const []).take(8).whereType<Map>())
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Symbols.notifications_active_rounded),
                title: Text((raw['title'] ?? 'VOIDCORE').toString()),
                subtitle: Text((raw['body'] ?? '').toString()),
              ),
            const SizedBox(height: 20),
            _sectionTitle(context, 'Wallet Transactions', Symbols.history_rounded),
            for (final raw in (_data['transactions'] as List? ?? const []).take(10).whereType<Map>())
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon((raw['amount'] as num? ?? 0) >= 0 ? Symbols.add_circle_rounded : Symbols.remove_circle_rounded),
                title: Text((raw['description'] ?? 'Wallet transaction').toString()),
                subtitle: Text('${raw['created_at'] ?? ''}'.replaceFirst('T', ' ').split('.').first),
                trailing: Text('${(raw['amount'] as num? ?? 0) >= 0 ? '+' : ''}${raw['amount']}',
                  style: TextStyle(fontWeight: FontWeight.w800, color: (raw['amount'] as num? ?? 0) >= 0 ? Colors.green : theme.colorScheme.error)),
              ),
          ]),
        ),
      ),
      if (_busy) Positioned.fill(child: ColoredBox(
        color: Colors.black.withValues(alpha: .35),
        child: const Center(child: CircularProgressIndicator()),
      )),
    ]);
  }

  List<Widget> _staggeredChildren(List<Widget> children) => [
    for (var index = 0; index < children.length; index++)
      AppStaggeredEntrance(
        key: ValueKey('store-${_selectedCategoryId ?? 'all'}-$index'),
        index: index,
        child: children[index],
      ),
  ];

  Widget _sectionTitle(BuildContext context, String title, IconData icon) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(children: [Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary), const SizedBox(width: 8),
      Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))]),
  );

  Widget _infoCard(BuildContext context, String title, String subtitle, IconData icon) => Card(
    child: ListTile(leading: Icon(icon), title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)), subtitle: Text(subtitle)),
  );

  Widget _planCard(Map<String, dynamic> plan) {
    final theme = Theme.of(context);
    final pro = plan['tier_key'] == 'pro';
    final days = (plan['duration_days'] as num?)?.toInt() ?? 0;
    final quota = ((plan['daily_quota_bytes'] as num?)?.toInt() ?? 0) / 1000000000;
    final vcoin = (plan['price_vcoin'] as num?)?.toInt() ?? 0;
    final cash = plan['price_cash'];
    final canCoins = plan['allow_vcoin'] == true && vcoin > 0;
    final canCash = plan['allow_manual_cash'] == true && (cash as num? ?? 0) > 0;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(pro ? Symbols.workspace_premium_rounded : Symbols.shield_rounded, color: pro ? const Color(0xffffc45c) : theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(child: Text((plan['name'] ?? 'Subscription').toString(), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
            Text('$days days', style: theme.textTheme.labelLarge),
          ]),
          const SizedBox(height: 8),
          Text('${quota.toStringAsFixed(0)} GB daily quota'),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (canCoins) FilledButton.icon(onPressed: _busy ? null : () => _buyWithVcoins(plan),
              icon: const Icon(Symbols.toll_rounded), label: Text('$vcoin VCoins')),
            if (canCash) OutlinedButton.icon(onPressed: _busy ? null : () => _buyWithCash(itemType: 'subscription', itemId: plan['id'].toString()),
              icon: const Icon(Symbols.credit_card_rounded), label: Text('${_cash(cash)} cash')),
            if (!canCoins && !canCash) const Chip(label: Text('Not available yet')),
          ]),
        ]),
      ),
    );
  }

  Widget _packageCard(Map<String, dynamic> pack) {
    final base = (pack['base_vcoins'] as num?)?.toInt() ?? 0;
    final bonus = (pack['bonus_vcoins'] as num?)?.toInt() ?? 0;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: const Icon(Symbols.card_giftcard_rounded),
        title: Text((pack['name'] ?? '$base VCoins').toString()),
        subtitle: Text('$base VCoins + $bonus bonus VCoins'),
        trailing: Text('${_cash(pack['price_cash'])}', style: const TextStyle(fontWeight: FontWeight.w800)),
        onTap: _busy ? null : () => _buyWithCash(itemType: 'vcoin_package', itemId: pack['id'].toString()),
      ),
    );
  }

  Widget _statusChip(String status) => Chip(
    label: Text(status.replaceAll('_', ' '), style: const TextStyle(fontSize: 11)),
    visualDensity: VisualDensity.compact,
  );
}
