import 'package:flutter/material.dart';
import '../services/voidcore_auth.dart';

class CommerceLocalStore {
  static const productsKey = 'voidcore.store.products.v1';
  static const ordersKey = 'voidcore.store.orders.v1';
  static const paymentsKey = 'voidcore.store.payments.v1';
  static const giftCardsKey = 'voidcore.store.giftcards.v1';
  static const promoCodesKey = 'voidcore.store.promos.v1';
  static const redeemedKey = 'voidcore.store.redeemed.v1';
  static const walletBalancesKey = 'voidcore.store.wallets.v1';
  static const entitlementsKey = 'voidcore.store.entitlements.v1';

  static List<Map<String,dynamic>> _mapRows(dynamic value) =>
      (value as List? ?? const []).whereType<Map>()
          .map((e) => Map<String,dynamic>.from(e)).toList();

  static Map<String,dynamic> _productFromServer(Map<String,dynamic> row) {
    final coin = row['type'] == 'coin';
    final prices = row['prices'] is Map
        ? Map<String,dynamic>.from(row['prices'] as Map)
        : <String,dynamic>{};
    return {
      'id': row['id'], 'type': coin ? 'coin' : 'sub', 'name': row['name'],
      'amount': row['amount'] ?? 0, 'bonus': row['bonus'] ?? 0,
      'price': row['price_toman'] ?? 0, 'volume': row['volume_label'] ?? _volumeLabel(row['volume_bytes']),
      'volumeBytes': row['volume_bytes'] ?? 0, 'prices': prices,
      'features': row['features'] ?? const [], 'enabled': row['enabled'] == true,
    };
  }

  static String _volumeLabel(dynamic bytes) {
    final n = (bytes as num?)?.toInt() ?? 0;
    if (n <= 0) return '—';
    final gb = n / 1073741824;
    return '${gb.toStringAsFixed(gb == gb.roundToDouble() ? 0 : 1)} GB';
  }

  static Map<String,dynamic> _orderFromServer(Map<String,dynamic> row) => {
    'id': row['id'], 'product': row['product_name'], 'ownerId': row['user_id'],
    'fullName': row['full_name'], 'email': row['email'],
    'paymentMethod': row['payment_method'], 'originalPrice': row['original_price_toman'],
    'price': row['final_price_toman'], 'discount': row['discount_toman'],
    'status': row['status'], 'paymentStatus': row['payment_status'],
    'paymentReference': row['payment_reference'], 'createdAt': row['created_at'],
  };

  static Map<String,dynamic> _paymentFromServer(Map<String,dynamic> row) => {
    'id': row['order_id'], 'product': row['product_name'] ?? 'Payment',
    'ownerId': row['user_id'], 'price': row['amount_toman'],
    'paymentMethod': row['method'], 'status': row['status'],
    'paymentReference': row['payment_reference'], 'createdAt': row['created_at'],
  };

  static Future<List<Map<String,dynamic>>> products() async {
    final data = await VoidcoreAuthService().commerceRequest({'action':'products'});
    return _mapRows(data['products']).map(_productFromServer).toList();
  }

  static Future<void> save(List<Map<String,dynamic>> rows) async {
    final auth = VoidcoreAuthService();
    for (final item in rows) {
      final coin = item['type'] == 'coin';
      await auth.commerceRequest({'action':'admin-save-product','product':{
        'id': item['id'], 'type': coin ? 'coin' : 'subscription',
        'name': item['name'], 'amount': item['amount'] ?? 0,
        'bonus': item['bonus'] ?? 0, 'price_toman': item['price'] ?? 0,
        'volume_bytes': item['volumeBytes'] ?? _parseVolume(item['volume']),
        'prices': item['prices'] ?? {}, 'features': item['features'] ?? [],
        'enabled': item['enabled'] != false,
      }});
    }
  }

  static int _parseVolume(dynamic value) {
    final text = (value ?? '').toString().toUpperCase().replaceAll('GB','').trim();
    final gb = double.tryParse(text) ?? 0;
    return (gb * 1073741824).round();
  }

  static Future<List<Map<String,dynamic>>> records(String key) async {
    final auth = VoidcoreAuthService();
    if (key == ordersKey) {
      final data = await auth.commerceRequest({'action':'my-orders'});
      return _mapRows(data['orders']).map(_orderFromServer).toList();
    }
    if (key == paymentsKey) {
      final data = await auth.commerceRequest({'action':'my-payments'});
      return _mapRows(data['payments']).map(_paymentFromServer).toList();
    }
    // Gift cards and promo management are moved in the next commerce migration step.
    throw Exception('This commerce record type is not connected to Supabase yet.');
  }

  static Future<List<Map<String,dynamic>>> adminRecords(String key) async {
    final action = key == ordersKey ? 'admin-orders' : 'admin-payments';
    final data = await VoidcoreAuthService().commerceRequest({'action':action});
    return key == ordersKey
      ? _mapRows(data['orders']).map(_orderFromServer).toList()
      : _mapRows(data['payments']).map(_paymentFromServer).toList();
  }

  static Future<void> reviewCardPayment(String orderId, String decision) async {
    await VoidcoreAuthService().commerceRequest({
      'action':'admin-review-card-payment',
      'orderId':orderId,
      'decision':decision,
    });
  }

  static Future<void> saveRecords(String key,List<Map<String,dynamic>> rows) async {
    throw Exception('Local commerce writes are disabled. This record type needs its Supabase endpoint.');
  }

  static String normalizeCode(String value)=>value.trim().toUpperCase().replaceAll(' ','');
  static String formatCount(dynamic value){
    final number=(value as num?)?.toInt()??0;
    return number.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'),(_)=>',');
  }

  static Future<int> walletBalance(String ownerId) async {
    final data = await VoidcoreAuthService().commerceRequest({'action':'wallet'});
    return (data['balance'] as num?)?.toInt() ?? 0;
  }

  static Future<Map<String,dynamic>?> redeemGiftCard(String code,String ownerId) async {
    throw Exception('Gift card redemption is not connected to Supabase yet.');
  }

  static Future<Map<String,dynamic>?> findPromo(String code) async {
    throw Exception('Promo codes are not connected to Supabase yet.');
  }

  static Future<void> addOrder(
    Map<String,dynamic> item,
    int months,
    String ownerId, {
    required String fullName,
    required String email,
    required String paymentMethod,
    required int discount,
    required int finalPrice,
    String? promoCode,
    required String paymentReference,
  }) async {
    await VoidcoreAuthService().commerceRequest({
      'action':'create-order', 'productId':item['id'], 'months':months,
      'fullName':fullName.trim(), 'email':email.trim(),
      'paymentMethod':paymentMethod, 'paymentReference':paymentReference.trim(),
      'promoCode':promoCode,
    });
  }
}

class StorePage extends StatefulWidget {
  final String initialCategory;
  const StorePage({super.key,this.initialCategory='Coins'});
  @override State<StorePage> createState()=>_StorePageState();
}
class _StorePageState extends State<StorePage> {
  List<Map<String,dynamic>> items=[];
  bool loading=true;
  String category='Coins';
  final Map<String,String> selectedPeriods={};
  String _periodFor(Map<String,dynamic> item)=>selectedPeriods[(item['id']??item['name']).toString()]??'1';
  final List<Map<String,dynamic>> basket=[];

  @override
  void initState(){
    super.initState();
    category=widget.initialCategory;
    load();
  }

  Future<void> load() async {
    final v=await CommerceLocalStore.products();
    if(mounted)setState(() { items=v; loading=false; });
  }

  String money(dynamic value){
    final n=(value as num?)?.toInt()??0;
    if(n<=0)return 'Price not set';
    return n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'),(_)=>',')+' T';
  }

  Future<void> choose(Map<String,dynamic> item,{String? selectedPeriod,int? fixedCost}) async {
    final selected=selectedPeriod??_periodFor(item);
    final prices=item['prices'] as Map?;
    final rawCost=fixedCost??(item['type']=='coin'?item['price']:(prices?[selected]??0));
    final cost=(rawCost as num? ?? 0).toInt();
    if(cost<=0){
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('The price for this product has not been configured yet.')),
      );
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(
      builder:(_)=>CheckoutPage(
        item:Map<String,dynamic>.from(item),
        months:item['type']=='coin'?0:int.parse(selected),
        originalPrice:cost,
      ),
    ));
  }


  void addToBasket(Map<String,dynamic> item) {
    final prices=item['prices'] as Map? ?? {};
    final selected=_periodFor(item);
    final cost=(prices[selected] as num? ?? 0).toInt();
    if(cost<=0){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('The price for this plan has not been configured yet.')));
      return;
    }
    setState(()=>basket.add({'item':Map<String,dynamic>.from(item),'period':selected,'cost':cost}));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('${item['name']} added to basket')));
  }

  Future<void> openBasket() async {
    await showModalBottomSheet<void>(
      context:context,
      isScrollControlled:true,
      showDragHandle:true,
      builder:(sheetContext)=>SafeArea(
        child:Padding(
          padding:const EdgeInsets.fromLTRB(18,8,18,22),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Your basket (${basket.length})',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900)),
            const SizedBox(height:12),
            if(basket.isEmpty)const Padding(padding:EdgeInsets.all(18),child:Text('Your basket is empty.')),
            for(var i=0;i<basket.length;i++)...[
              ListTile(
                contentPadding:EdgeInsets.zero,
                title:Text(basket[i]['item']['name'].toString(),style:const TextStyle(fontWeight:FontWeight.w800)),
                subtitle:Text('${basket[i]['item']['volume']} · ${periodName(basket[i]['period'])} · ${money(basket[i]['cost'])}'),
                trailing:IconButton(icon:const Icon(Icons.delete_outline_rounded),onPressed:()=>setState(()=>basket.removeAt(i))),
                onTap:() async {
                  final entry=basket[i];
                  Navigator.pop(sheetContext);
                  await choose(entry['item'],selectedPeriod:entry['period'],fixedCost:entry['cost']);
                },
              ),
            ],
            if(basket.isNotEmpty)const Padding(padding:EdgeInsets.only(top:4),child:Text('برای ادامه خرید، روی محصول موردنظر بزنید تا وارد Checkout شوید.',style:TextStyle(fontSize:12))),
          ]),
        ),
      ),
    );
  }

  String periodName(String value)=>switch(value){'1'=>'Monthly','3'=>'3 Months','6'=>'6 Months',_=>'Yearly'};

  @override Widget build(BuildContext context){
    final theme=Theme.of(context);final scheme=theme.colorScheme;
    final shown=items.where((e)=>e['enabled']!=false&&(category=='All'||(category=='Coins'?e['type']=='coin':(e['type']=='sub'||e['type']=='subscription')))).toList();
    return Scaffold(appBar:AppBar(title:const Text('VOIDCORE Store'),actions:[IconButton(onPressed:openBasket,icon:Stack(clipBehavior:Clip.none,children:[const Icon(Icons.shopping_basket_outlined),if(basket.isNotEmpty)Positioned(right:-7,top:-7,child:Container(padding:const EdgeInsets.all(3),decoration:const BoxDecoration(color:Color(0xFF9B6BFF),shape:BoxShape.circle),child:Text('${basket.length}',style:const TextStyle(color:Colors.white,fontSize:10,fontWeight:FontWeight.w900))))])),IconButton(onPressed:load,icon:const Icon(Icons.refresh_rounded))]),
      body:loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(16),children:[
        Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),gradient:const LinearGradient(colors:[Color(0xFF211637),Color(0xFF39205F)])),child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('VOIDCORE STORE',style:TextStyle(color:Colors.white70,fontWeight:FontWeight.w800,letterSpacing:1.4)),SizedBox(height:8),Text('Upgrade your experience',style:TextStyle(color:Colors.white,fontSize:23,fontWeight:FontWeight.w900)),Text('VCoin packages and plans',style:TextStyle(color:Colors.white70))])),
        const SizedBox(height:18),
        SegmentedButton<String>(segments:const [ButtonSegment(value:'All',label:Text('All'),icon:Icon(Icons.apps_rounded)),ButtonSegment(value:'Coins',label:Text('Coins'),icon:Icon(Icons.toll_rounded)),ButtonSegment(value:'Plan',label:Text('Plan'),icon:Icon(Icons.workspace_premium_rounded))],selected:{category},onSelectionChanged:(v)=>setState(()=>category=v.first)),
        if(category=='Plan')... [const SizedBox(height:12),Card(child:ListTile(leading:const Icon(Icons.shield_rounded),title:const Text('Free'),subtitle:const Text('500 MB · Free plan is not sold in Store'),trailing:const Text('FREE',style:TextStyle(color:Colors.green,fontWeight:FontWeight.w900))))],
        for(final item in shown)...[
          const SizedBox(height:10),
          TweenAnimationBuilder<double>(
            tween:Tween<double>(begin:0,end:1),
            duration:const Duration(milliseconds:420),
            curve:Curves.easeOutCubic,
            builder:(context,progress,child)=>Opacity(
              opacity:progress,
              child:Transform.translate(
                offset:Offset(0,16*(1-progress)),
                child:child,
              ),
            ),
            child:Card(
            clipBehavior:Clip.antiAlias,
            child:Padding(
              padding:const EdgeInsets.all(16),
              child:item['type']=='coin'
                ?Row(children:[
                    Container(width:48,height:48,decoration:BoxDecoration(color:scheme.primary.withValues(alpha:.13),borderRadius:BorderRadius.circular(14)),child:Icon(Icons.toll_rounded,color:scheme.primary,size:27)),
                    const SizedBox(width:12),
                    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      Text(item['name'].toString(),style:theme.textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w900)),
                      Text(CommerceLocalStore.formatCount(item['amount'])+' VCoins'+((item['bonus']??0)>0?' + '+CommerceLocalStore.formatCount(item['bonus'])+' bonus':''),style:theme.textTheme.bodySmall?.copyWith(color:scheme.onSurfaceVariant)),
                      const SizedBox(height:5),
                      Text(money(item['price']),style:TextStyle(color:scheme.primary,fontWeight:FontWeight.w900)),
                    ])),
                    FilledButton(onPressed:()=>choose(item),child:const Text('Select')),
                  ])
                :Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Row(children:[
                      Container(width:48,height:48,decoration:BoxDecoration(color:scheme.primary.withValues(alpha:.13),borderRadius:BorderRadius.circular(14)),child:Icon(Icons.workspace_premium_rounded,color:scheme.primary,size:27)),
                      const SizedBox(width:12),
                      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                        Text(item['name'].toString(),style:theme.textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w900)),
                        Text(item['volume'].toString()+' · '+periodLabel(_periodFor(item)),style:theme.textTheme.bodySmall?.copyWith(color:scheme.onSurfaceVariant)),
                      ])),
                      AnimatedSwitcher(
                        duration:const Duration(milliseconds:240),
                        switchInCurve:Curves.easeOutCubic,
                        switchOutCurve:Curves.easeInCubic,
                        transitionBuilder:(child,animation)=>FadeTransition(
                          opacity:animation,
                          child:ScaleTransition(scale:Tween<double>(begin:.94,end:1).animate(animation),child:child),
                        ),
                        child:DropdownButtonHideUnderline(
                          key:ValueKey('period-${_periodFor(item)}'),
                          child:DropdownButton<String>(
                            value:_periodFor(item),
                            isDense:true,
                            borderRadius:BorderRadius.circular(14),
                            items:const [
                              DropdownMenuItem(value:'1',child:Text('Monthly')),
                              DropdownMenuItem(value:'3',child:Text('3 Months')),
                              DropdownMenuItem(value:'6',child:Text('6 Months')),
                              DropdownMenuItem(value:'12',child:Text('Yearly')),
                            ],
                            onChanged:(value){
                              if(value==null)return;
                              setState(()=>selectedPeriods[(item['id']??item['name']).toString()]=value);
                            },
                          ),
                        ),
                      ),
                    ]),
                    const SizedBox(height:14),
                    Align(
                      alignment:Alignment.centerRight,
                      child:AnimatedSwitcher(
                        duration:const Duration(milliseconds:240),
                        transitionBuilder:(child,animation)=>FadeTransition(
                          opacity:animation,
                          child:SlideTransition(
                            position:Tween<Offset>(begin:const Offset(0,.12),end:Offset.zero).animate(animation),
                            child:child,
                          ),
                        ),
                        child:Text(
                          money((item['prices'] as Map?)?[_periodFor(item)]??0),
                          key:ValueKey('price-${_periodFor(item)}-${(item['prices'] as Map?)?[_periodFor(item)]??0}'),
                          style:TextStyle(color:scheme.primary,fontWeight:FontWeight.w900,fontSize:17),
                        ),
                      ),
                    ),
                    const SizedBox(height:14),
                    Text('Features',style:theme.textTheme.titleSmall?.copyWith(fontWeight:FontWeight.w900)),
                    const SizedBox(height:7),
                    if((item['features'] as List? ?? const []).isEmpty)
                      Text('Plan features will be announced soon.',style:theme.textTheme.bodySmall?.copyWith(color:scheme.onSurfaceVariant))
                    else
                      for(final feature in (item['features'] as List))
                        Padding(padding:const EdgeInsets.only(bottom:6),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
                          Icon(Icons.check_circle_rounded,size:17,color:scheme.primary),
                          const SizedBox(width:8),
                          Expanded(child:Text(feature.toString(),style:theme.textTheme.bodyMedium)),
                        ])),
                    const SizedBox(height:12),
                    SizedBox(width:double.infinity,child:FilledButton.icon(
                      onPressed:()=>addToBasket(item),
                      icon:const Icon(Icons.add_shopping_cart_rounded),
                      label:const Text('Add to basket'),
                    )),
                  ]),
            ),
            ),
          ),
        ],
        if(shown.isEmpty)const Padding(padding:EdgeInsets.all(24),child:Text('No products available.',textAlign:TextAlign.center)),
        const SizedBox(height:16),const _CommerceNotice(),
      ]));
  }
  String periodLabel(String value)=>switch(value){'1'=>'Monthly','3'=>'3 Months','6'=>'6 Months',_=>'Yearly'};
}

class CheckoutPage extends StatefulWidget {
  final Map<String,dynamic> item;
  final int months;
  final int originalPrice;

  const CheckoutPage({
    super.key,
    required this.item,
    required this.months,
    required this.originalPrice,
  });

  @override
  State<CheckoutPage> createState()=>_CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  final _nameController=TextEditingController();
  final _emailController=TextEditingController();
  final _promoController=TextEditingController();
  final _paymentReferenceController=TextEditingController();
  String _paymentMethod='card_to_card';
  int _walletBalance=0;
  bool _walletLoading=true;
  int _discount=0;
  bool _promoApplied=false;
  bool _submitting=false;

  @override
  void initState(){
    super.initState();
    if(widget.item['type']!='coin') _loadWallet(); else _walletLoading=false;
  }

  Future<void> _loadWallet() async {
    try {
      final user=await VoidcoreAuthService().currentUser();
      final ownerId=(user?['id']??'').toString();
      if(ownerId.isEmpty) throw Exception('Sign in to continue.');
      final balance=await CommerceLocalStore.walletBalance(ownerId);
      if(mounted)setState(()=>_walletBalance=balance);
    } catch (_) {
      // Balance is checked again by the server during checkout.
    } finally {
      if(mounted)setState(()=>_walletLoading=false);
    }
  }

  @override
  void dispose(){
    _nameController.dispose();
    _emailController.dispose();
    _promoController.dispose();
    _paymentReferenceController.dispose();
    super.dispose();
  }

  String _money(int value)=>value.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_)=>',',
  )+' T';

  Future<void> _applyPromo() async {
    final code=_promoController.text.trim();
    if(code.isEmpty){
      setState((){_discount=0;_promoApplied=false;});
      return;
    }
    final promo=await CommerceLocalStore.findPromo(code);
    if(promo==null){
      setState((){_discount=0;_promoApplied=false;});
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Promo code is invalid, expired, or unavailable.')),
      );
      return;
    }
    final raw=(promo['value'] as num?)?.toInt()??0;
    final calculated=promo['kind']=='percent'
      ?(widget.originalPrice*raw/100).round()
      :raw;
    setState((){
      _discount=calculated.clamp(0,widget.originalPrice).toInt();
      _promoApplied=true;
    });
  }

  Future<void> _submit() async {
    final fullName=_nameController.text.trim();
    final email=_emailController.text.trim();
    final total=(widget.originalPrice-_discount).clamp(0,widget.originalPrice).toInt();
    if(fullName.length<2){
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Enter your full name.')),
      );
      return;
    }
    if(!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+
    try{
      final user=await VoidcoreAuthService().currentUser();
      final ownerId=(user?['id']??'guest').toString();
      await CommerceLocalStore.addOrder(
        widget.item,
        widget.months,
        ownerId,
        fullName:fullName,
        email:email,
        paymentMethod:_paymentMethod,
        discount:_discount,
        finalPrice:(widget.originalPrice-_discount).clamp(0,widget.originalPrice).toInt(),
        promoCode:_promoApplied?_promoController.text.trim():null,
        paymentReference:paymentReference,
      );
      if(!mounted)return;
      await showDialog<void>(
        context:context,
        builder:(dialogContext)=>AlertDialog(
          icon:const Icon(Icons.receipt_long_rounded,size:34),
          title:Text(_paymentMethod=='buy_with_vcoin'?'Payment successful':'Order created'),
          content:Text(_paymentMethod=='buy_with_vcoin'
            ? 'Payment completed successfully. ${((total+999)~/1000)} VCoins were deducted from your wallet and your plan is active.'
            : 'Your order and transfer reference have been submitted. Payment status: Awaiting admin confirmation. Your plan or VCoins will be delivered after an administrator verifies the transfer.'),
          actions:[
            FilledButton(
              onPressed:()=>Navigator.pop(dialogContext),
              child:const Text('Done'),
            ),
          ],
        ),
      );
      if(mounted)Navigator.pop(context);
    }catch(error){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('Could not create order: $error')),
      );
    }finally{
      if(mounted)setState(()=>_submitting=false);
    }
  }

  @override
  Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    final total=(widget.originalPrice-_discount).clamp(0,widget.originalPrice).toInt();
    return Scaffold(
      appBar:AppBar(title:const Text('Checkout')),
      body:ListView(
        padding:const EdgeInsets.all(16),
        children:[
          _CheckoutSection(
            title:'Customer information',
            child:Column(children:[
              TextField(
                controller:_nameController,
                textCapitalization:TextCapitalization.words,
                textInputAction:TextInputAction.next,
                decoration:const InputDecoration(
                  labelText:'Full name',
                  prefixIcon:Icon(Icons.person_outline_rounded),
                ),
              ),
              const SizedBox(height:12),
              TextField(
                controller:_emailController,
                keyboardType:TextInputType.emailAddress,
                textInputAction:TextInputAction.next,
                decoration:const InputDecoration(
                  labelText:'Email',
                  prefixIcon:Icon(Icons.email_outlined),
                ),
              ),
            ]),
          ),
          const SizedBox(height:14),
          _CheckoutSection(
            title:'Order summary',
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(widget.item['name'].toString(),
                style:const TextStyle(fontWeight:FontWeight.w800,fontSize:16)),
              if(widget.months>0)
                Padding(
                  padding:const EdgeInsets.only(top:4),
                  child:Text(switch(widget.months){
                    1=>'Monthly',
                    3=>'3 Months',
                    6=>'6 Months',
                    _=>'Yearly',
                  },style:TextStyle(color:scheme.onSurfaceVariant)),
                ),
              const SizedBox(height:12),
              _CheckoutPriceRow(label:'Subtotal',value:_money(widget.originalPrice)),
              if(_discount>0)
                _CheckoutPriceRow(label:'Discount',value:'− ${_money(_discount)}'),
              const Divider(height:22),
              _CheckoutPriceRow(label:'Total',value:_money(total),strong:true),
            ]),
          ),
          const SizedBox(height:14),
          _CheckoutSection(
            title:'Promo code',
            child:Column(children:[
              Row(children:[
                Expanded(child:TextField(
                  controller:_promoController,
                  textCapitalization:TextCapitalization.characters,
                  decoration:const InputDecoration(
                    hintText:'Enter promo code',
                    prefixIcon:Icon(Icons.local_offer_outlined),
                  ),
                )),
                const SizedBox(width:8),
                FilledButton.tonal(onPressed:_applyPromo,child:const Text('Apply')),
              ]),
              if(_promoApplied)
                Padding(
                  padding:const EdgeInsets.only(top:8),
                  child:Row(children:[
                    Icon(Icons.check_circle_rounded,color:scheme.primary,size:17),
                    const SizedBox(width:6),
                    Text('Discount applied',style:TextStyle(color:scheme.primary,fontWeight:FontWeight.w700)),
                  ]),
                ),
            ]),
          ),
          const SizedBox(height:14),
          _CheckoutSection(
            title:'Payment method',
            child:Column(children:[
              _PaymentMethodTile(
                selected:_paymentMethod=='card_to_card',
                onTap:()=>setState(()=>_paymentMethod='card_to_card'),
                leading:Container(
                  width:48,height:48,
                  decoration:BoxDecoration(
                    color:scheme.primary.withValues(alpha:.13),
                    borderRadius:BorderRadius.circular(14),
                  ),
                  child:Icon(Icons.credit_card_rounded,color:scheme.primary,size:27),
                ),
                title:'Card to Card',
                subtitle:'Manual bank transfer',
              ),
              if(widget.item['type']!='coin')...[
                const SizedBox(height:10),
                _PaymentMethodTile(
                  selected:_paymentMethod=='buy_with_vcoin',
                  onTap:(){
                    if(_walletLoading)return;
                    final requiredCoins=(total+999)~/1000;
                    if(_walletBalance<requiredCoins){
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content:Text('Not enough VCoins in your wallet.')),
                      );
                      return;
                    }
                    setState(()=>_paymentMethod='buy_with_vcoin');
                  },
                  leading:Container(
                    width:48,height:48,
                    decoration:BoxDecoration(
                      color:const Color(0xFFFFC857).withValues(alpha:.14),
                      borderRadius:BorderRadius.circular(14),
                    ),
                    child:const Icon(Icons.toll_rounded,color:Color(0xFFFFC857),size:27),
                  ),
                  title:'Buy with VCoin',
                  subtitle:_walletLoading?'Loading wallet balance...':'Balance: '+CommerceLocalStore.formatCount(_walletBalance)+' VCoins · Required: '+CommerceLocalStore.formatCount((total+999)~/1000)+' VCoins',
                ),
              ],
              if(_paymentMethod=='card_to_card')...[
                const SizedBox(height:14),
                TextField(
                  controller:_paymentReferenceController,
                  textInputAction:TextInputAction.done,
                  decoration:const InputDecoration(
                    labelText:'Bank transfer reference / tracking code',
                    hintText:'Enter the reference code from your receipt',
                    prefixIcon:Icon(Icons.receipt_long_rounded),
                    border:OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height:8),
                Text('After submitting, an admin will verify the transfer before activating the plan or adding VCoins.',
                  style:Theme.of(context).textTheme.bodySmall?.copyWith(color:scheme.onSurfaceVariant)),
              ],
              const SizedBox(height:10),
              Opacity(
                opacity:.38,
                child:_PaymentMethodTile(
                  selected:false,
                  enabled:false,
                  onTap:(){},
                  leading:const _ZibalLogo(),
                  title:'Zibal Gateway',
                  subtitle:'Soon...',
                ),
              ),
              const SizedBox(height:10),
              Opacity(
                opacity:.38,
                child:_PaymentMethodTile(
                  selected:false,
                  enabled:false,
                  onTap:(){},
                  leading:const _CryptoLogo(),
                  title:'Crypto',
                  subtitle:'Soon...',
                ),
              ),
            ]),
          ),
          const SizedBox(height:20),
          SizedBox(
            height:52,
            child:FilledButton(
              onPressed:_submitting?null:_submit,
              child:_submitting
                ?const SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2))
                :Text(_paymentMethod=='buy_with_vcoin'?'Pay ${CommerceLocalStore.formatCount((total+999)~/1000)} VCoins':'Place order · ${_money(total)}',style:const TextStyle(fontWeight:FontWeight.w800)),
            ),
          ),
          const SizedBox(height:12),
          Text(
            'Rate: 1,000 Toman = 1 VCoin. VCoin payments are available for plans. Zibal and Crypto are coming soon; card-to-card orders remain pending until verified.',
            textAlign:TextAlign.center,
            style:Theme.of(context).textTheme.bodySmall?.copyWith(color:scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _CheckoutSection extends StatelessWidget {
  final String title;
  final Widget child;
  const _CheckoutSection({required this.title,required this.child});

  @override
  Widget build(BuildContext context){
    return Card(
      child:Padding(
        padding:const EdgeInsets.all(16),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(title,style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w900)),
          const SizedBox(height:14),
          child,
        ]),
      ),
    );
  }
}

class _CheckoutPriceRow extends StatelessWidget {
  final String label;
  final String value;
  final bool strong;
  const _CheckoutPriceRow({required this.label,required this.value,this.strong=false});

  @override
  Widget build(BuildContext context){
    final style=strong
      ?Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w900)
      :Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding:const EdgeInsets.symmetric(vertical:3),
      child:Row(children:[
        Expanded(child:Text(label,style:style)),
        Text(value,style:style),
      ]),
    );
  }
}

class _PaymentMethodTile extends StatelessWidget {
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;
  final Widget leading;
  final String title;
  final String subtitle;
  final Widget? trailing;

  const _PaymentMethodTile({
    required this.selected,
    required this.onTap,
    required this.leading,
    required this.title,
    required this.subtitle,
    this.enabled=true,
    this.trailing,
  });

  @override
  Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    return Material(
      color:selected?scheme.primary.withValues(alpha:.10):scheme.surfaceContainerLow,
      borderRadius:BorderRadius.circular(16),
      child:InkWell(
        onTap:enabled?onTap:null,
        borderRadius:BorderRadius.circular(16),
        child:Container(
          padding:const EdgeInsets.all(12),
          decoration:BoxDecoration(
            borderRadius:BorderRadius.circular(16),
            border:Border.all(
              color:selected?scheme.primary:scheme.outlineVariant.withValues(alpha:.65),
              width:selected?1.5:1,
            ),
          ),
          child:Row(children:[
            leading,
            const SizedBox(width:12),
            Expanded(child:Column(
              crossAxisAlignment:CrossAxisAlignment.start,
              children:[
                Text(title,style:const TextStyle(fontWeight:FontWeight.w800)),
                const SizedBox(height:3),
                Text(subtitle,style:Theme.of(context).textTheme.bodySmall),
              ],
            )),
            if(trailing!=null)trailing!,
            if(enabled)
              Radio<bool>(
                value:true,
                groupValue:selected,
                onChanged:(_)=>onTap(),
              ),
          ]),
        ),
      ),
    );
  }
}

class _ZibalLogo extends StatelessWidget {
  const _ZibalLogo();

  @override
  Widget build(BuildContext context){
    const brand=Color(0xFF3A3AE4);
    return Container(
      width:48,height:48,
      decoration:BoxDecoration(
        color:brand.withValues(alpha:.12),
        borderRadius:BorderRadius.circular(14),
      ),
      child:Stack(
        alignment:Alignment.center,
        children:[
          Positioned(left:10,top:10,child:Transform.rotate(angle:.785398,child:Container(width:11,height:11,decoration:const BoxDecoration(color:brand,borderRadius:BorderRadius.all(Radius.circular(2)))))),
          Positioned(right:10,top:10,child:Transform.rotate(angle:.785398,child:Container(width:11,height:11,decoration:const BoxDecoration(color:brand,borderRadius:BorderRadius.all(Radius.circular(2)))))),
          Positioned(left:10,bottom:10,child:Transform.rotate(angle:.785398,child:Container(width:11,height:11,decoration:const BoxDecoration(color:brand,borderRadius:BorderRadius.all(Radius.circular(2)))))),
          Positioned(right:10,bottom:10,child:Transform.rotate(angle:.785398,child:Container(width:11,height:11,decoration:const BoxDecoration(color:brand,borderRadius:BorderRadius.all(Radius.circular(2)))))),
        ],
      ),
    );
  }
}

class _CryptoLogo extends StatelessWidget {
  const _CryptoLogo();

  @override
  Widget build(BuildContext context){
    const gold=Color(0xFFF0A928);
    return Container(
      width:48,height:48,
      decoration:BoxDecoration(
        color:gold.withValues(alpha:.13),
        borderRadius:BorderRadius.circular(14),
      ),
      child:const Center(
        child:Icon(Icons.currency_bitcoin_rounded,color:gold,size:29),
      ),
    );
  }
}

class AdminCommercePage extends StatefulWidget {
  final String section;const AdminCommercePage({super.key,required this.section});
  @override State<AdminCommercePage> createState()=>_AdminCommercePageState();
}
class _AdminCommercePageState extends State<AdminCommercePage>{
  List<Map<String,dynamic>> items=[];List<Map<String,dynamic>> orders=[];List<Map<String,dynamic>> payments=[];bool loading=true;
  @override void initState(){super.initState();load();}
  Future<void> load()async{
    try{
      final a=await CommerceLocalStore.products();
      final b=await CommerceLocalStore.adminRecords(CommerceLocalStore.ordersKey);
      final d=await CommerceLocalStore.adminRecords(CommerceLocalStore.paymentsKey);
      if(mounted)setState((){items=a;orders=b;payments=d;loading=false;});
    }catch(error){if(mounted){setState(()=>loading=false);ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not load commerce records: $error')));}}
  }
  String money(dynamic v){final n=(v as num?)?.toInt()??0;return n<=0?'Not set':n.toString()+' T';}
  @override Widget build(BuildContext context){return Column(children:[Padding(padding:const EdgeInsets.fromLTRB(16,12,16,8),child:Row(children:[Expanded(child:Text(widget.section,style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900))),IconButton(onPressed:load,icon:const Icon(Icons.refresh_rounded))])),Expanded(child:loading?const Center(child:CircularProgressIndicator()):switch(widget.section){'Store'=>storeBody(),'Orders'=>ordersBody(),'Payments'=>recordsBody(payments),'VCoin Management'=>walletBody(),'Plans'=>plansBody(),_=>storeBody()})]);}
  Widget storeBody()=>ListView(padding:const EdgeInsets.all(16),children:[Text('Product management',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900)),const Text('ویرایش قیمت، نام، حجم و وضعیت محصولات. تغییرات فقط روی همین دستگاه ذخیره می‌شوند.'),const SizedBox(height:12),for(final item in items)Card(child:ListTile(leading:Icon(item['type']=='coin'?Icons.toll_rounded:Icons.workspace_premium_rounded),title:Text(item['name'].toString()),subtitle:Text(item['type']=='coin'?(CommerceLocalStore.formatCount(item['amount'])+' VCoins · '+money(item['price'])):(item['volume'].toString()+' · '+(item['prices'] as Map).entries.map((e)=>e.key+'M '+money(e.value)).join(' / '))),trailing:PopupMenuButton<String>(onSelected:(v)=>v=='edit'?edit(item):toggle(item),itemBuilder:(_)=>const [PopupMenuItem(value:'edit',child:Text('Edit')),PopupMenuItem(value:'toggle',child:Text('Enable / disable'))]))),const _CommerceNotice()]);
  Future<void> toggle(Map<String,dynamic> item)async{final next=items.map((e)=>e['id']==item['id']?({...e,'enabled':e['enabled']!=true}):e).toList();await CommerceLocalStore.save(next);if(mounted)setState(()=>items=next);}
  Future<void> edit(Map<String,dynamic> item)async{
    final name=TextEditingController(text:item['name'].toString());final amount=TextEditingController(text:(item['amount']??'').toString());final volume=TextEditingController(text:(item['volume']??'').toString());final price=TextEditingController(text:(item['price']??0).toString());final bonus=TextEditingController(text:(item['bonus']??0).toString());final prices=Map<String,dynamic>.from(item['prices'] as Map? ?? {});final coin=item['type']=='coin';
    final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text('Edit '+item['name'].toString()),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:name,decoration:const InputDecoration(labelText:'Name')),if(coin)...[TextField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'VCoin amount')),TextField(controller:bonus,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Bonus VCoins')),TextField(controller:price,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Price (Toman)'))]else... [TextField(controller:volume,decoration:const InputDecoration(labelText:'Volume')),for(final p in const [('1','Monthly'),('3','3 Months'),('6','6 Months'),('12','Yearly')])TextField(key:ValueKey(p.$1),controller:TextEditingController(text:(prices[p.$1]??0).toString()),keyboardType:TextInputType.number,decoration:InputDecoration(labelText:p.$2+' price (Toman)'),onChanged:(v)=>prices[p.$1]=int.tryParse(v)??0)] ])),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Save'))]));
    if(ok!=true)return;final next=items.map((e){if(e['id']!=item['id'])return e;final v=Map<String,dynamic>.from(e)..['name']=name.text.trim();if(coin){v['amount']=int.tryParse(amount.text)??e['amount'];v['bonus']=int.tryParse(bonus.text)??0;v['price']=int.tryParse(price.text)??0;}else{v['volume']=volume.text.trim();v['prices']=prices;}return v;}).toList();await CommerceLocalStore.save(next);if(mounted)setState(()=>items=next);
  }
  Widget recordsBody(List<Map<String,dynamic>> records)=>records.isEmpty?const Center(child:Padding(padding:EdgeInsets.all(24),child:Text('No payment records yet.'))):ListView(padding:const EdgeInsets.all(16),children:[for(final r in records)Card(child:ListTile(leading:const Icon(Icons.payments_rounded),title:Text((r['product']??r['id']).toString()),subtitle:Text(r['id'].toString()+' · '+money(r['price'])+' · '+r['status'].toString()+' · '+(r['paymentReference']??'').toString()))) ,const _CommerceNotice()]);
  Widget ordersBody()=>orders.isEmpty?const Center(child:Padding(padding:EdgeInsets.all(24),child:Text('No orders yet.'))):ListView(padding:const EdgeInsets.all(16),children:[
    for(final order in orders)Card(
      child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text((order['product']??'Order').toString(),style:const TextStyle(fontWeight:FontWeight.w900,fontSize:16)),
        const SizedBox(height:5),
        Text('${order['id']} · ${money(order['price'])}'),
        Text('${order['paymentMethod']} · ${order['paymentStatus']??order['status']}'),
        if((order['paymentReference']??'').toString().isNotEmpty)
          SelectableText('Reference: ${order['paymentReference']}'),
        if((order['fullName']??'').toString().isNotEmpty)Text('${order['fullName']} · ${order['email']}'),
        if(order['paymentMethod']=='card_to_card' && order['paymentStatus']=='Awaiting payment')...[
          const SizedBox(height:10),
          Row(children:[
            Expanded(child:OutlinedButton.icon(
              onPressed:()=>_review(order,'reject'),
              icon:const Icon(Icons.close_rounded),label:const Text('Reject'),
              style:OutlinedButton.styleFrom(foregroundColor:Colors.red),
            )),
            const SizedBox(width:8),
            Expanded(child:FilledButton.icon(
              onPressed:()=>_review(order,'approve'),
              icon:const Icon(Icons.check_circle_rounded),label:const Text('Confirm payment'),
            )),
          ]),
        ],
      ])),
    ),
  ]);
  Future<void> _review(Map<String,dynamic> order,String decision)async{
    final id=(order['id']??'').toString();
    if(id.isEmpty)return;
    try{
      await CommerceLocalStore.reviewCardPayment(id,decision);
      if(!mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(decision=='approve'?'Payment confirmed and product delivered.':'Payment rejected.')));
      await load();
    }catch(error){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not review payment: $error')));
    }
  }
  Widget walletBody()=>ListView(padding:const EdgeInsets.all(18),children:const [ListTile(leading:Icon(Icons.toll_rounded),title:Text('VCoin wallet'),subtitle:Text('موجودی واقعی به کیف پول سرور متصل نیست. شارژ یا کسر سکه از این صفحه انجام نمی‌شود.')), _CommerceNotice()]);
  Widget plansBody()=>ListView(padding:const EdgeInsets.all(18),children:const [ListTile(leading:Icon(Icons.shield_rounded),title:Text('Free'),subtitle:Text('500 MB · not sold')),ListTile(leading:Icon(Icons.workspace_premium_rounded),title:Text('Plus'),subtitle:Text('50 GB · Monthly / 3 / 6 / 12 months')),ListTile(leading:Icon(Icons.workspace_premium_rounded),title:Text('Pro'),subtitle:Text('150 GB · Monthly / 3 / 6 / 12 months')),_CommerceNotice()]);
}

class _CommerceNotice extends StatelessWidget{const _CommerceNotice();@override Widget build(BuildContext context)=>Container(margin:const EdgeInsets.only(top:12),padding:const EdgeInsets.all(13),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha:.5),borderRadius:BorderRadius.circular(13)),child:const Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(Icons.info_outline_rounded,size:19),SizedBox(width:9),Expanded(child:Text('Android-only local preview. Data is saved on this device only. Real payments, admin approval, shared wallet balances and VPN plan enforcement require a secure server connection.'))]));}

class MyOrdersPage extends StatefulWidget {
  const MyOrdersPage({super.key});
  @override State<MyOrdersPage> createState()=>_MyOrdersPageState();
}
class _MyOrdersPageState extends State<MyOrdersPage> {
  List<Map<String,dynamic>> records=[];
  @override void initState(){super.initState();_load();}
  Future<void> _load() async {final r=await CommerceLocalStore.records(CommerceLocalStore.ordersKey);final user=await VoidcoreAuthService().currentUser();final id=(user?['id']??'guest').toString();if(mounted)setState(()=>records=r.where((e)=>e['ownerId']==id).toList());}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('My Orders'),actions:[IconButton(onPressed:_load,icon:const Icon(Icons.refresh_rounded))]),body:records.isEmpty?const Center(child:Text('No local order drafts yet.')):ListView(padding:const EdgeInsets.all(16),children:[for(final r in records)Card(child:ListTile(leading:const Icon(Icons.receipt_long_rounded),title:Text((r['product']??'Order').toString()),subtitle:Text((r['id']??'').toString()+' · '+(r['status']??'').toString()))),const _CommerceNotice()]));
}

class RedeemPage extends StatefulWidget {
  const RedeemPage({super.key});
  @override State<RedeemPage> createState()=>_RedeemPageState();
}
class _RedeemPageState extends State<RedeemPage>{
  final controller=TextEditingController();bool busy=false;String? message;
  @override void dispose(){controller.dispose();super.dispose();}
  Future<void> redeem()async{
    final code=controller.text.trim();if(code.isEmpty)return;
    setState(()=>busy=true);final user=await VoidcoreAuthService().currentUser();final id=(user?['id']??'guest').toString();
    final result=await CommerceLocalStore.redeemGiftCard(code,id);
    if(!mounted)return;setState(() { busy=false; message=result?['error']?.toString()??(result?['rewardType']=='coins'?'${CommerceLocalStore.formatCount(result?['amount'])} VCoins به کیف پول محلی اضافه شد':'پلن ${result?['name']} · ${result?['volume']} · ${result?['days']} روز فعال شد'); }); 
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Redeem Gift Card')),body:ListView(padding:const EdgeInsets.all(20),children:[
    const Icon(Icons.card_giftcard_rounded,size:54),const SizedBox(height:18),
    const Text('Enter your gift card code',textAlign:TextAlign.center,style:TextStyle(fontSize:20,fontWeight:FontWeight.w800)),
    const SizedBox(height:16),TextField(controller:controller,textCapitalization:TextCapitalization.characters,decoration:const InputDecoration(labelText:'Gift card code',border:OutlineInputBorder())),
    const SizedBox(height:12),FilledButton(onPressed:busy?null:redeem,child:busy?const CircularProgressIndicator():const Text('Redeem')),
    if(message!=null)Padding(padding:const EdgeInsets.only(top:14),child:Text(message!,textAlign:TextAlign.center)),
    const _CommerceNotice(),
  ]));
}

class AdminCodeManagementPage extends StatefulWidget {
  final String kind;const AdminCodeManagementPage({super.key,required this.kind});
  @override State<AdminCodeManagementPage> createState()=>_AdminCodeManagementPageState();
}
class _AdminCodeManagementPageState extends State<AdminCodeManagementPage>{
  List<Map<String,dynamic>> rows=[];bool loading=true;
  String get key=>widget.kind=='Gift Cards'?CommerceLocalStore.giftCardsKey:CommerceLocalStore.promoCodesKey;
  @override void initState(){super.initState();load();}
  Future<void> load()async{final v=await CommerceLocalStore.records(key);if(mounted)setState(() { rows=v; loading=false; });}
  Future<void> create()async{
    final code=TextEditingController(text:'VOID-'+DateTime.now().millisecondsSinceEpoch.toString().substring(7));
    final value=TextEditingController(text:'100');
    final name=TextEditingController(text:'VOIDCORE Plus');
    final volume=TextEditingController(text:'50 GB');
    final days=TextEditingController(text:'30');
    final limit=TextEditingController(text:'1');
    String reward='coins';String promoKind='percent';String? expiry;
    final isGift=widget.kind=='Gift Cards';
    final ok=await showDialog<bool>(context:context,builder:(c)=>StatefulBuilder(builder:(c,setDialog)=>AlertDialog(
      title:Text('Create ${widget.kind == 'Gift Cards'?'Gift Card':'Promo Code'}'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:code,decoration:const InputDecoration(labelText:'Code')),
        if(isGift)...[
          DropdownButtonFormField<String>(value:reward,decoration:const InputDecoration(labelText:'Reward type'),items:const [DropdownMenuItem(value:'coins',child:Text('VCoins')),DropdownMenuItem(value:'subscription',child:Text('Plan'))],onChanged:(v)=>setDialog(()=>reward=v??'coins')),
          if(reward=='coins')TextField(controller:value,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'VCoin amount')),
          if(reward=='subscription')...[
            TextField(controller:name,decoration:const InputDecoration(labelText:'Plan name')),
            TextField(controller:volume,decoration:const InputDecoration(labelText:'Volume (e.g. 50 GB)')),
            TextField(controller:days,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Duration (days)')),
          ],
        ]else...[
          DropdownButtonFormField<String>(value:promoKind,decoration:const InputDecoration(labelText:'Discount type'),items:const [DropdownMenuItem(value:'percent',child:Text('Percentage')),DropdownMenuItem(value:'fixed',child:Text('Fixed amount (Toman)'))],onChanged:(v)=>setDialog(()=>promoKind=v??'percent')),
          TextField(controller:value,keyboardType:TextInputType.number,decoration:InputDecoration(labelText:promoKind=='percent'?'Discount (%)':'Discount (Toman)')),
        ],
        TextField(controller:limit,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Maximum uses (0 = unlimited)')),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Create'))],
    )));
    if(ok!=true)return;
    final normalized=CommerceLocalStore.normalizeCode(code.text);if(normalized.isEmpty)return;
    rows.insert(0,isGift?{'code':normalized,'rewardType':reward,'amount':int.tryParse(value.text)??0,'name':name.text,'volume':volume.text,'days':int.tryParse(days.text)??30,'limit':int.tryParse(limit.text)??1,'used':0,'enabled':true}:{'code':normalized,'kind':promoKind,'value':int.tryParse(value.text)??0,'limit':int.tryParse(limit.text)??0,'used':0,'enabled':true});
    await CommerceLocalStore.saveRecords(key,rows);if(mounted)setState((){});
  }
  Future<void> toggle(Map<String,dynamic> row)async{final i=rows.indexOf(row);rows[i]={...row,'enabled':row['enabled']!=true};await CommerceLocalStore.saveRecords(key,rows);if(mounted)setState((){});}
  @override Widget build(BuildContext context)=>Column(children:[
    Padding(padding:const EdgeInsets.fromLTRB(16,12,16,8),child:Row(children:[Expanded(child:Text(widget.kind,style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900))),FilledButton.icon(onPressed:create,icon:const Icon(Icons.add),label:const Text('Create'))])),
    Expanded(child:loading?const Center(child:CircularProgressIndicator()):rows.isEmpty?Center(child:Text('No ${widget.kind.toLowerCase()} created yet.')):ListView(padding:const EdgeInsets.all(12),children:[for(final row in rows)Card(child:ListTile(leading:Icon(widget.kind=='Gift Cards'?Icons.card_giftcard_rounded:Icons.local_offer_rounded),title:Text(row['code'].toString(),style:const TextStyle(fontWeight:FontWeight.w800)),subtitle:Text(widget.kind=='Gift Cards'?(row['rewardType']=='coins'?' ${CommerceLocalStore.formatCount(row['amount'])} VCoins · ${CommerceLocalStore.formatCount(row['used'])}/${CommerceLocalStore.formatCount(row['limit'])} uses':'${row['name']} · ${row['volume']} · ${row['days']} days'):'${row['kind']=='percent'?'${row['value']}%':'${row['value']} T'} discount · ${row['used']} used'),trailing:Switch(value:row['enabled']==true,onChanged:(_)=>toggle(row))))])),
    const _CommerceNotice(),
  ]);
}
).hasMatch(email)){
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Enter a valid email address.')),
      );
      return;
    }
    final paymentReference=_paymentReferenceController.text.trim();
    if(_paymentMethod=='card_to_card' && paymentReference.length<4){
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Enter the bank transfer reference code.')),
      );
      return;
    }
    setState(()=>_submitting=true);
    try{
      final user=await VoidcoreAuthService().currentUser();
      final ownerId=(user?['id']??'guest').toString();
      await CommerceLocalStore.addOrder(
        widget.item,
        widget.months,
        ownerId,
        fullName:fullName,
        email:email,
        paymentMethod:_paymentMethod,
        discount:_discount,
        finalPrice:(widget.originalPrice-_discount).clamp(0,widget.originalPrice).toInt(),
        promoCode:_promoApplied?_promoController.text.trim():null,
      );
      if(!mounted)return;
      await showDialog<void>(
        context:context,
        builder:(dialogContext)=>AlertDialog(
          icon:const Icon(Icons.receipt_long_rounded,size:34),
          title:Text(_paymentMethod=='buy_with_vcoin'?'Payment successful':'Order created'),
          content:Text(_paymentMethod=='buy_with_vcoin'
            ? 'Payment completed successfully. ${((total+999)~/1000)} VCoins were deducted from your wallet and your plan is active.'
            : 'Your order and transfer reference were submitted. Payment is awaiting administrator confirmation. The plan or VCoins will be delivered only after the transfer is verified.'),
          actions:[
            FilledButton(
              onPressed:()=>Navigator.pop(dialogContext),
              child:const Text('Done'),
            ),
          ],
        ),
      );
      if(mounted)Navigator.pop(context);
    }catch(error){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('Could not create order: $error')),
      );
    }finally{
      if(mounted)setState(()=>_submitting=false);
    }
  }

  @override
  Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    final total=(widget.originalPrice-_discount).clamp(0,widget.originalPrice).toInt();
    return Scaffold(
      appBar:AppBar(title:const Text('Checkout')),
      body:ListView(
        padding:const EdgeInsets.all(16),
        children:[
          _CheckoutSection(
            title:'Customer information',
            child:Column(children:[
              TextField(
                controller:_nameController,
                textCapitalization:TextCapitalization.words,
                textInputAction:TextInputAction.next,
                decoration:const InputDecoration(
                  labelText:'Full name',
                  prefixIcon:Icon(Icons.person_outline_rounded),
                ),
              ),
              const SizedBox(height:12),
              TextField(
                controller:_emailController,
                keyboardType:TextInputType.emailAddress,
                textInputAction:TextInputAction.next,
                decoration:const InputDecoration(
                  labelText:'Email',
                  prefixIcon:Icon(Icons.email_outlined),
                ),
              ),
            ]),
          ),
          const SizedBox(height:14),
          _CheckoutSection(
            title:'Order summary',
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(widget.item['name'].toString(),
                style:const TextStyle(fontWeight:FontWeight.w800,fontSize:16)),
              if(widget.months>0)
                Padding(
                  padding:const EdgeInsets.only(top:4),
                  child:Text(switch(widget.months){
                    1=>'Monthly',
                    3=>'3 Months',
                    6=>'6 Months',
                    _=>'Yearly',
                  },style:TextStyle(color:scheme.onSurfaceVariant)),
                ),
              const SizedBox(height:12),
              _CheckoutPriceRow(label:'Subtotal',value:_money(widget.originalPrice)),
              if(_discount>0)
                _CheckoutPriceRow(label:'Discount',value:'− ${_money(_discount)}'),
              const Divider(height:22),
              _CheckoutPriceRow(label:'Total',value:_money(total),strong:true),
            ]),
          ),
          const SizedBox(height:14),
          _CheckoutSection(
            title:'Promo code',
            child:Column(children:[
              Row(children:[
                Expanded(child:TextField(
                  controller:_promoController,
                  textCapitalization:TextCapitalization.characters,
                  decoration:const InputDecoration(
                    hintText:'Enter promo code',
                    prefixIcon:Icon(Icons.local_offer_outlined),
                  ),
                )),
                const SizedBox(width:8),
                FilledButton.tonal(onPressed:_applyPromo,child:const Text('Apply')),
              ]),
              if(_promoApplied)
                Padding(
                  padding:const EdgeInsets.only(top:8),
                  child:Row(children:[
                    Icon(Icons.check_circle_rounded,color:scheme.primary,size:17),
                    const SizedBox(width:6),
                    Text('Discount applied',style:TextStyle(color:scheme.primary,fontWeight:FontWeight.w700)),
                  ]),
                ),
            ]),
          ),
          const SizedBox(height:14),
          _CheckoutSection(
            title:'Payment method',
            child:Column(children:[
              _PaymentMethodTile(
                selected:_paymentMethod=='card_to_card',
                onTap:()=>setState(()=>_paymentMethod='card_to_card'),
                leading:Container(
                  width:48,height:48,
                  decoration:BoxDecoration(
                    color:scheme.primary.withValues(alpha:.13),
                    borderRadius:BorderRadius.circular(14),
                  ),
                  child:Icon(Icons.credit_card_rounded,color:scheme.primary,size:27),
                ),
                title:'Card to Card',
                subtitle:'Manual bank transfer',
              ),
              if(widget.item['type']!='coin')...[
                const SizedBox(height:10),
                _PaymentMethodTile(
                  selected:_paymentMethod=='buy_with_vcoin',
                  onTap:(){
                    if(_walletLoading)return;
                    final requiredCoins=(total+999)~/1000;
                    if(_walletBalance<requiredCoins){
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content:Text('Not enough VCoins in your wallet.')),
                      );
                      return;
                    }
                    setState(()=>_paymentMethod='buy_with_vcoin');
                  },
                  leading:Container(
                    width:48,height:48,
                    decoration:BoxDecoration(
                      color:const Color(0xFFFFC857).withValues(alpha:.14),
                      borderRadius:BorderRadius.circular(14),
                    ),
                    child:const Icon(Icons.toll_rounded,color:Color(0xFFFFC857),size:27),
                  ),
                  title:'Buy with VCoin',
                  subtitle:_walletLoading?'Loading wallet balance...':'Balance: '+CommerceLocalStore.formatCount(_walletBalance)+' VCoins · Required: '+CommerceLocalStore.formatCount((total+999)~/1000)+' VCoins',
                ),
              ],
              const SizedBox(height:10),
              Opacity(
                opacity:.38,
                child:_PaymentMethodTile(
                  selected:false,
                  enabled:false,
                  onTap:(){},
                  leading:const _ZibalLogo(),
                  title:'Zibal Gateway',
                  subtitle:'Soon...',
                ),
              ),
              const SizedBox(height:10),
              Opacity(
                opacity:.38,
                child:_PaymentMethodTile(
                  selected:false,
                  enabled:false,
                  onTap:(){},
                  leading:const _CryptoLogo(),
                  title:'Crypto',
                  subtitle:'Soon...',
                ),
              ),
            ]),
          ),
          const SizedBox(height:20),
          SizedBox(
            height:52,
            child:FilledButton(
              onPressed:_submitting?null:_submit,
              child:_submitting
                ?const SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2))
                :Text(_paymentMethod=='buy_with_vcoin'?'Pay ${CommerceLocalStore.formatCount((total+999)~/1000)} VCoins':'Place order · ${_money(total)}',style:const TextStyle(fontWeight:FontWeight.w800)),
            ),
          ),
          const SizedBox(height:12),
          Text(
            'Rate: 1,000 Toman = 1 VCoin. VCoin payments are available for plans. Zibal and Crypto are coming soon; card-to-card orders remain pending until verified.',
            textAlign:TextAlign.center,
            style:Theme.of(context).textTheme.bodySmall?.copyWith(color:scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _CheckoutSection extends StatelessWidget {
  final String title;
  final Widget child;
  const _CheckoutSection({required this.title,required this.child});

  @override
  Widget build(BuildContext context){
    return Card(
      child:Padding(
        padding:const EdgeInsets.all(16),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(title,style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w900)),
          const SizedBox(height:14),
          child,
        ]),
      ),
    );
  }
}

class _CheckoutPriceRow extends StatelessWidget {
  final String label;
  final String value;
  final bool strong;
  const _CheckoutPriceRow({required this.label,required this.value,this.strong=false});

  @override
  Widget build(BuildContext context){
    final style=strong
      ?Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w900)
      :Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding:const EdgeInsets.symmetric(vertical:3),
      child:Row(children:[
        Expanded(child:Text(label,style:style)),
        Text(value,style:style),
      ]),
    );
  }
}

class _PaymentMethodTile extends StatelessWidget {
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;
  final Widget leading;
  final String title;
  final String subtitle;
  final Widget? trailing;

  const _PaymentMethodTile({
    required this.selected,
    required this.onTap,
    required this.leading,
    required this.title,
    required this.subtitle,
    this.enabled=true,
    this.trailing,
  });

  @override
  Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    return Material(
      color:selected?scheme.primary.withValues(alpha:.10):scheme.surfaceContainerLow,
      borderRadius:BorderRadius.circular(16),
      child:InkWell(
        onTap:enabled?onTap:null,
        borderRadius:BorderRadius.circular(16),
        child:Container(
          padding:const EdgeInsets.all(12),
          decoration:BoxDecoration(
            borderRadius:BorderRadius.circular(16),
            border:Border.all(
              color:selected?scheme.primary:scheme.outlineVariant.withValues(alpha:.65),
              width:selected?1.5:1,
            ),
          ),
          child:Row(children:[
            leading,
            const SizedBox(width:12),
            Expanded(child:Column(
              crossAxisAlignment:CrossAxisAlignment.start,
              children:[
                Text(title,style:const TextStyle(fontWeight:FontWeight.w800)),
                const SizedBox(height:3),
                Text(subtitle,style:Theme.of(context).textTheme.bodySmall),
              ],
            )),
            if(trailing!=null)trailing!,
            if(enabled)
              Radio<bool>(
                value:true,
                groupValue:selected,
                onChanged:(_)=>onTap(),
              ),
          ]),
        ),
      ),
    );
  }
}

class _ZibalLogo extends StatelessWidget {
  const _ZibalLogo();

  @override
  Widget build(BuildContext context){
    const brand=Color(0xFF3A3AE4);
    return Container(
      width:48,height:48,
      decoration:BoxDecoration(
        color:brand.withValues(alpha:.12),
        borderRadius:BorderRadius.circular(14),
      ),
      child:Stack(
        alignment:Alignment.center,
        children:[
          Positioned(left:10,top:10,child:Transform.rotate(angle:.785398,child:Container(width:11,height:11,decoration:const BoxDecoration(color:brand,borderRadius:BorderRadius.all(Radius.circular(2)))))),
          Positioned(right:10,top:10,child:Transform.rotate(angle:.785398,child:Container(width:11,height:11,decoration:const BoxDecoration(color:brand,borderRadius:BorderRadius.all(Radius.circular(2)))))),
          Positioned(left:10,bottom:10,child:Transform.rotate(angle:.785398,child:Container(width:11,height:11,decoration:const BoxDecoration(color:brand,borderRadius:BorderRadius.all(Radius.circular(2)))))),
          Positioned(right:10,bottom:10,child:Transform.rotate(angle:.785398,child:Container(width:11,height:11,decoration:const BoxDecoration(color:brand,borderRadius:BorderRadius.all(Radius.circular(2)))))),
        ],
      ),
    );
  }
}

class _CryptoLogo extends StatelessWidget {
  const _CryptoLogo();

  @override
  Widget build(BuildContext context){
    const gold=Color(0xFFF0A928);
    return Container(
      width:48,height:48,
      decoration:BoxDecoration(
        color:gold.withValues(alpha:.13),
        borderRadius:BorderRadius.circular(14),
      ),
      child:const Center(
        child:Icon(Icons.currency_bitcoin_rounded,color:gold,size:29),
      ),
    );
  }
}

class AdminCommercePage extends StatefulWidget {
  final String section;const AdminCommercePage({super.key,required this.section});
  @override State<AdminCommercePage> createState()=>_AdminCommercePageState();
}
class _AdminCommercePageState extends State<AdminCommercePage>{
  List<Map<String,dynamic>> items=[];List<Map<String,dynamic>> orders=[];List<Map<String,dynamic>> payments=[];bool loading=true;
  @override void initState(){super.initState();load();}
  Future<void> load()async{final a=await CommerceLocalStore.products();final b=await CommerceLocalStore.records(CommerceLocalStore.ordersKey);final d=await CommerceLocalStore.records(CommerceLocalStore.paymentsKey);if(mounted)setState(() { items=a; orders=b; payments=d; loading=false; });}
  String money(dynamic v){final n=(v as num?)?.toInt()??0;return n<=0?'Not set':n.toString()+' T';}
  @override Widget build(BuildContext context){return Column(children:[Padding(padding:const EdgeInsets.fromLTRB(16,12,16,8),child:Row(children:[Expanded(child:Text(widget.section,style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900))),IconButton(onPressed:load,icon:const Icon(Icons.refresh_rounded))])),Expanded(child:loading?const Center(child:CircularProgressIndicator()):switch(widget.section){'Store'=>storeBody(),'Orders'=>recordsBody(orders),'Payments'=>recordsBody(payments),'VCoin Management'=>walletBody(),'Plans'=>plansBody(),_=>storeBody()})]);}
  Widget storeBody()=>ListView(padding:const EdgeInsets.all(16),children:[Text('Product management',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900)),const Text('ویرایش قیمت، نام، حجم و وضعیت محصولات. تغییرات فقط روی همین دستگاه ذخیره می‌شوند.'),const SizedBox(height:12),for(final item in items)Card(child:ListTile(leading:Icon(item['type']=='coin'?Icons.toll_rounded:Icons.workspace_premium_rounded),title:Text(item['name'].toString()),subtitle:Text(item['type']=='coin'?(CommerceLocalStore.formatCount(item['amount'])+' VCoins · '+money(item['price'])):(item['volume'].toString()+' · '+(item['prices'] as Map).entries.map((e)=>e.key+'M '+money(e.value)).join(' / '))),trailing:PopupMenuButton<String>(onSelected:(v)=>v=='edit'?edit(item):toggle(item),itemBuilder:(_)=>const [PopupMenuItem(value:'edit',child:Text('Edit')),PopupMenuItem(value:'toggle',child:Text('Enable / disable'))]))),const _CommerceNotice()]);
  Future<void> toggle(Map<String,dynamic> item)async{final next=items.map((e)=>e['id']==item['id']?({...e,'enabled':e['enabled']!=true}):e).toList();await CommerceLocalStore.save(next);if(mounted)setState(()=>items=next);}
  Future<void> edit(Map<String,dynamic> item)async{
    final name=TextEditingController(text:item['name'].toString());final amount=TextEditingController(text:(item['amount']??'').toString());final volume=TextEditingController(text:(item['volume']??'').toString());final price=TextEditingController(text:(item['price']??0).toString());final bonus=TextEditingController(text:(item['bonus']??0).toString());final prices=Map<String,dynamic>.from(item['prices'] as Map? ?? {});final coin=item['type']=='coin';
    final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text('Edit '+item['name'].toString()),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:name,decoration:const InputDecoration(labelText:'Name')),if(coin)...[TextField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'VCoin amount')),TextField(controller:bonus,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Bonus VCoins')),TextField(controller:price,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Price (Toman)'))]else... [TextField(controller:volume,decoration:const InputDecoration(labelText:'Volume')),for(final p in const [('1','Monthly'),('3','3 Months'),('6','6 Months'),('12','Yearly')])TextField(key:ValueKey(p.$1),controller:TextEditingController(text:(prices[p.$1]??0).toString()),keyboardType:TextInputType.number,decoration:InputDecoration(labelText:p.$2+' price (Toman)'),onChanged:(v)=>prices[p.$1]=int.tryParse(v)??0)] ])),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Save'))]));
    if(ok!=true)return;final next=items.map((e){if(e['id']!=item['id'])return e;final v=Map<String,dynamic>.from(e)..['name']=name.text.trim();if(coin){v['amount']=int.tryParse(amount.text)??e['amount'];v['bonus']=int.tryParse(bonus.text)??0;v['price']=int.tryParse(price.text)??0;}else{v['volume']=volume.text.trim();v['prices']=prices;}return v;}).toList();await CommerceLocalStore.save(next);if(mounted)setState(()=>items=next);
  }
  Widget recordsBody(List<Map<String,dynamic>> records)=>records.isEmpty?const Center(child:Padding(padding:EdgeInsets.all(24),child:Text('No local records yet.'))):ListView(padding:const EdgeInsets.all(16),children:[for(final r in records)Card(child:ListTile(leading:const Icon(Icons.receipt_long_rounded),title:Text((r['product']??r['id']).toString()),subtitle:Text(r['id'].toString()+' · '+money(r['price'])+' · '+r['status'].toString()))) ,const _CommerceNotice()]);
  Widget walletBody()=>ListView(padding:const EdgeInsets.all(18),children:const [ListTile(leading:Icon(Icons.toll_rounded),title:Text('VCoin wallet'),subtitle:Text('موجودی واقعی به کیف پول سرور متصل نیست. شارژ یا کسر سکه از این صفحه انجام نمی‌شود.')), _CommerceNotice()]);
  Widget plansBody()=>ListView(padding:const EdgeInsets.all(18),children:const [ListTile(leading:Icon(Icons.shield_rounded),title:Text('Free'),subtitle:Text('500 MB · not sold')),ListTile(leading:Icon(Icons.workspace_premium_rounded),title:Text('Plus'),subtitle:Text('50 GB · Monthly / 3 / 6 / 12 months')),ListTile(leading:Icon(Icons.workspace_premium_rounded),title:Text('Pro'),subtitle:Text('150 GB · Monthly / 3 / 6 / 12 months')),_CommerceNotice()]);
}

class _CommerceNotice extends StatelessWidget{const _CommerceNotice();@override Widget build(BuildContext context)=>Container(margin:const EdgeInsets.only(top:12),padding:const EdgeInsets.all(13),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha:.5),borderRadius:BorderRadius.circular(13)),child:const Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(Icons.info_outline_rounded,size:19),SizedBox(width:9),Expanded(child:Text('Android-only local preview. Data is saved on this device only. Real payments, admin approval, shared wallet balances and VPN plan enforcement require a secure server connection.'))]));}

class MyOrdersPage extends StatefulWidget {
  const MyOrdersPage({super.key});
  @override State<MyOrdersPage> createState()=>_MyOrdersPageState();
}
class _MyOrdersPageState extends State<MyOrdersPage> {
  List<Map<String,dynamic>> records=[];
  @override void initState(){super.initState();_load();}
  Future<void> _load() async {final r=await CommerceLocalStore.records(CommerceLocalStore.ordersKey);final user=await VoidcoreAuthService().currentUser();final id=(user?['id']??'guest').toString();if(mounted)setState(()=>records=r.where((e)=>e['ownerId']==id).toList());}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('My Orders'),actions:[IconButton(onPressed:_load,icon:const Icon(Icons.refresh_rounded))]),body:records.isEmpty?const Center(child:Text('No local order drafts yet.')):ListView(padding:const EdgeInsets.all(16),children:[for(final r in records)Card(child:ListTile(leading:const Icon(Icons.receipt_long_rounded),title:Text((r['product']??'Order').toString()),subtitle:Text((r['id']??'').toString()+' · '+(r['status']??'').toString()))),const _CommerceNotice()]));
}

class RedeemPage extends StatefulWidget {
  const RedeemPage({super.key});
  @override State<RedeemPage> createState()=>_RedeemPageState();
}
class _RedeemPageState extends State<RedeemPage>{
  final controller=TextEditingController();bool busy=false;String? message;
  @override void dispose(){controller.dispose();super.dispose();}
  Future<void> redeem()async{
    final code=controller.text.trim();if(code.isEmpty)return;
    setState(()=>busy=true);final user=await VoidcoreAuthService().currentUser();final id=(user?['id']??'guest').toString();
    final result=await CommerceLocalStore.redeemGiftCard(code,id);
    if(!mounted)return;setState(() { busy=false; message=result?['error']?.toString()??(result?['rewardType']=='coins'?'${CommerceLocalStore.formatCount(result?['amount'])} VCoins به کیف پول محلی اضافه شد':'پلن ${result?['name']} · ${result?['volume']} · ${result?['days']} روز فعال شد'); }); 
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Redeem Gift Card')),body:ListView(padding:const EdgeInsets.all(20),children:[
    const Icon(Icons.card_giftcard_rounded,size:54),const SizedBox(height:18),
    const Text('Enter your gift card code',textAlign:TextAlign.center,style:TextStyle(fontSize:20,fontWeight:FontWeight.w800)),
    const SizedBox(height:16),TextField(controller:controller,textCapitalization:TextCapitalization.characters,decoration:const InputDecoration(labelText:'Gift card code',border:OutlineInputBorder())),
    const SizedBox(height:12),FilledButton(onPressed:busy?null:redeem,child:busy?const CircularProgressIndicator():const Text('Redeem')),
    if(message!=null)Padding(padding:const EdgeInsets.only(top:14),child:Text(message!,textAlign:TextAlign.center)),
    const _CommerceNotice(),
  ]));
}

class AdminCodeManagementPage extends StatefulWidget {
  final String kind;const AdminCodeManagementPage({super.key,required this.kind});
  @override State<AdminCodeManagementPage> createState()=>_AdminCodeManagementPageState();
}
class _AdminCodeManagementPageState extends State<AdminCodeManagementPage>{
  List<Map<String,dynamic>> rows=[];bool loading=true;
  String get key=>widget.kind=='Gift Cards'?CommerceLocalStore.giftCardsKey:CommerceLocalStore.promoCodesKey;
  @override void initState(){super.initState();load();}
  Future<void> load()async{final v=await CommerceLocalStore.records(key);if(mounted)setState(() { rows=v; loading=false; });}
  Future<void> create()async{
    final code=TextEditingController(text:'VOID-'+DateTime.now().millisecondsSinceEpoch.toString().substring(7));
    final value=TextEditingController(text:'100');
    final name=TextEditingController(text:'VOIDCORE Plus');
    final volume=TextEditingController(text:'50 GB');
    final days=TextEditingController(text:'30');
    final limit=TextEditingController(text:'1');
    String reward='coins';String promoKind='percent';String? expiry;
    final isGift=widget.kind=='Gift Cards';
    final ok=await showDialog<bool>(context:context,builder:(c)=>StatefulBuilder(builder:(c,setDialog)=>AlertDialog(
      title:Text('Create ${widget.kind == 'Gift Cards'?'Gift Card':'Promo Code'}'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:code,decoration:const InputDecoration(labelText:'Code')),
        if(isGift)...[
          DropdownButtonFormField<String>(value:reward,decoration:const InputDecoration(labelText:'Reward type'),items:const [DropdownMenuItem(value:'coins',child:Text('VCoins')),DropdownMenuItem(value:'subscription',child:Text('Plan'))],onChanged:(v)=>setDialog(()=>reward=v??'coins')),
          if(reward=='coins')TextField(controller:value,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'VCoin amount')),
          if(reward=='subscription')...[
            TextField(controller:name,decoration:const InputDecoration(labelText:'Plan name')),
            TextField(controller:volume,decoration:const InputDecoration(labelText:'Volume (e.g. 50 GB)')),
            TextField(controller:days,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Duration (days)')),
          ],
        ]else...[
          DropdownButtonFormField<String>(value:promoKind,decoration:const InputDecoration(labelText:'Discount type'),items:const [DropdownMenuItem(value:'percent',child:Text('Percentage')),DropdownMenuItem(value:'fixed',child:Text('Fixed amount (Toman)'))],onChanged:(v)=>setDialog(()=>promoKind=v??'percent')),
          TextField(controller:value,keyboardType:TextInputType.number,decoration:InputDecoration(labelText:promoKind=='percent'?'Discount (%)':'Discount (Toman)')),
        ],
        TextField(controller:limit,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Maximum uses (0 = unlimited)')),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Create'))],
    )));
    if(ok!=true)return;
    final normalized=CommerceLocalStore.normalizeCode(code.text);if(normalized.isEmpty)return;
    rows.insert(0,isGift?{'code':normalized,'rewardType':reward,'amount':int.tryParse(value.text)??0,'name':name.text,'volume':volume.text,'days':int.tryParse(days.text)??30,'limit':int.tryParse(limit.text)??1,'used':0,'enabled':true}:{'code':normalized,'kind':promoKind,'value':int.tryParse(value.text)??0,'limit':int.tryParse(limit.text)??0,'used':0,'enabled':true});
    await CommerceLocalStore.saveRecords(key,rows);if(mounted)setState((){});
  }
  Future<void> toggle(Map<String,dynamic> row)async{final i=rows.indexOf(row);rows[i]={...row,'enabled':row['enabled']!=true};await CommerceLocalStore.saveRecords(key,rows);if(mounted)setState((){});}
  @override Widget build(BuildContext context)=>Column(children:[
    Padding(padding:const EdgeInsets.fromLTRB(16,12,16,8),child:Row(children:[Expanded(child:Text(widget.kind,style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900))),FilledButton.icon(onPressed:create,icon:const Icon(Icons.add),label:const Text('Create'))])),
    Expanded(child:loading?const Center(child:CircularProgressIndicator()):rows.isEmpty?Center(child:Text('No ${widget.kind.toLowerCase()} created yet.')):ListView(padding:const EdgeInsets.all(12),children:[for(final row in rows)Card(child:ListTile(leading:Icon(widget.kind=='Gift Cards'?Icons.card_giftcard_rounded:Icons.local_offer_rounded),title:Text(row['code'].toString(),style:const TextStyle(fontWeight:FontWeight.w800)),subtitle:Text(widget.kind=='Gift Cards'?(row['rewardType']=='coins'?' ${CommerceLocalStore.formatCount(row['amount'])} VCoins · ${CommerceLocalStore.formatCount(row['used'])}/${CommerceLocalStore.formatCount(row['limit'])} uses':'${row['name']} · ${row['volume']} · ${row['days']} days'):'${row['kind']=='percent'?'${row['value']}%':'${row['value']} T'} discount · ${row['used']} used'),trailing:Switch(value:row['enabled']==true,onChanged:(_)=>toggle(row))))])),
    const _CommerceNotice(),
  ]);
}
