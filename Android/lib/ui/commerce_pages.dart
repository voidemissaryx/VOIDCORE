import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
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
    'paymentReference': row['payment_reference'], 'receiptUrl': row['receipt_url'], 'createdAt': row['created_at'],
  };

  static Map<String,dynamic> _paymentFromServer(Map<String,dynamic> row) => {
    'id': row['order_id'], 'paymentId': row['id'], 'product': row['product_name'] ?? 'Payment',
    'ownerId': row['user_id'], 'price': row['amount_toman'],
    'paymentMethod': row['method'], 'status': row['status'],
    'paymentReference': row['payment_reference'], 'createdAt': row['created_at'],
  };

  static Future<List<Map<String,dynamic>>> products() async {
    final data = await VoidcoreAuthService().commerceRequest({'action':'products'});
    return _mapRows(data['products']).map(_productFromServer).toList();
  }

  static Future<List<Map<String,dynamic>>> adminProducts() async {
    final data = await VoidcoreAuthService().commerceRequest({'action':'admin-products'});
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
        'volume_bytes': item['volumeBytes'] ?? parseVolume(item['volume']),
        'prices': item['prices'] ?? {}, 'features': item['features'] ?? [],
        'enabled': item['enabled'] != false,
      }});
    }
  }

  static int parseVolume(dynamic value) {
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
    if (key == giftCardsKey) return adminGiftCards();
    if (key == promoCodesKey) return adminPromoCodes();
    throw Exception('Unsupported commerce record type: $key');
  }

  static Future<List<Map<String,dynamic>>> adminRecords(String key) async {
    final action = key == ordersKey ? 'admin-orders' : 'admin-payments';
    final data = await VoidcoreAuthService().commerceRequest({'action':action});
    return key == ordersKey
      ? _mapRows(data['orders']).map(_orderFromServer).toList()
      : _mapRows(data['payments']).map(_paymentFromServer).toList();
  }

  static Future<List<Map<String,dynamic>>> adminWallets() async {
    final data = await VoidcoreAuthService().commerceRequest({'action':'admin-vcoin-wallets'});
    return _mapRows(data['wallets']);
  }

  static Future<List<Map<String,dynamic>>> adminPlans() async {
    final data = await VoidcoreAuthService().commerceRequest({'action':'admin-plans'});
    return _mapRows(data['plans']).map(_productFromServer).toList();
  }

  static Future<List<Map<String,dynamic>>> adminGiftCards() async {
    final data = await VoidcoreAuthService().commerceRequest({'action':'admin-gift-cards'});
    return _mapRows(data['giftCards']).map((row) => {
      'code': row['code'], 'rewardType': row['reward_type'],
      'amount': row['amount'] ?? 0, 'name': row['plan_name'] ?? '',
      'volume': _volumeLabel(row['volume_bytes']), 'volumeBytes': row['volume_bytes'] ?? 0,
      'days': row['duration_days'] ?? 0, 'limit': row['max_uses'] ?? 0,
      'used': row['used_count'] ?? 0, 'enabled': row['enabled'] == true,
      'expiresAt': row['expires_at'],
    }).toList();
  }

  static Future<void> saveGiftCard(Map<String,dynamic> row) async {
    await VoidcoreAuthService().commerceRequest({
      'action':'admin-save-gift-card',
      'code': row['code'],
      'rewardType': row['rewardType'],
      'amount': row['amount'] ?? 0,
      'planName': row['name'] ?? '',
      'volumeBytes': row['volumeBytes'] ?? parseVolume(row['volume']),
      'durationDays': row['days'] ?? 0,
      'maxUses': row['limit'] ?? 0,
      'enabled': row['enabled'] != false,
    });
  }

  static Future<void> toggleGiftCard(String code, bool enabled) async {
    await VoidcoreAuthService().commerceRequest({
      'action':'admin-toggle-gift-card','code':code,'enabled':enabled,
    });
  }

  static Future<void> deleteGiftCard(String code) async {
    await VoidcoreAuthService().commerceRequest({'action':'admin-delete-gift-card','code':code});
  }

  static Future<List<Map<String,dynamic>>> adminPromoCodes() async {
    final data = await VoidcoreAuthService().commerceRequest({'action':'admin-promo-codes'});
    return _mapRows(data['promoCodes']).map((row) => {
      'code': row['code'], 'kind': row['discount_kind'],
      'value': row['discount_value'] ?? 0, 'limit': row['max_uses'] ?? 0,
      'used': row['used_count'] ?? 0, 'enabled': row['enabled'] == true,
      'expiresAt': row['expires_at'],
    }).toList();
  }

  static Future<void> savePromoCode(Map<String,dynamic> row) async {
    await VoidcoreAuthService().commerceRequest({
      'action':'admin-save-promo-code',
      'code':row['code'],'kind':row['kind'],'value':row['value'] ?? 0,
      'maxUses':row['limit'] ?? 0,'enabled':row['enabled'] != false,
      'expiresAt':row['expiresAt'],
    });
  }

  static Future<void> togglePromoCode(String code, bool enabled) async {
    await VoidcoreAuthService().commerceRequest({
      'action':'admin-toggle-promo-code','code':code,'enabled':enabled,
    });
  }

  static Future<void> deletePromoCode(String code) async {
    await VoidcoreAuthService().commerceRequest({'action':'admin-delete-promo-code','code':code});
  }

  static Future<int> adjustVCoins(String userId, int amount, String reason) async {
    final data = await VoidcoreAuthService().commerceRequest({
      'action':'admin-adjust-vcoins',
      'userId':userId,
      'amount':amount,
      'reason':reason.trim(),
    });
    final adjustment = data['adjustment'];
    if (adjustment is Map) return (adjustment['balance'] as num?)?.toInt() ?? 0;
    return 0;
  }

  static Future<void> reviewCardPayment(String orderId, String decision) async {
    await VoidcoreAuthService().commerceRequest({
      'action':'admin-review-card-payment',
      'orderId':orderId,
      'decision':decision,
    });
  }

  static Future<void> deleteAdminOrder(String orderId) async {
    await VoidcoreAuthService().commerceRequest({'action':'admin-delete-order','orderId':orderId});
  }

  static Future<void> deleteAdminPayment(String paymentId) async {
    await VoidcoreAuthService().commerceRequest({'action':'admin-delete-payment','paymentId':paymentId});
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
    final data = await VoidcoreAuthService().commerceRequest({'action':'redeem-gift-card','code':code});
    final value = data['redemption'];
    return value is Map ? Map<String,dynamic>.from(value) : null;
  }

  static Future<Map<String,dynamic>?> findPromo(String code) async {
    final data = await VoidcoreAuthService().commerceRequest({'action':'validate-promo','code':code});
    final value = data['promo'];
    return value is Map ? Map<String,dynamic>.from(value) : null;
  }

  static Future<Map<String,dynamic>> paymentCardSettings() async {
    final data = await VoidcoreAuthService().commerceRequest({'action':'payment-settings'});
    final value = data['settings'];
    return value is Map ? Map<String,dynamic>.from(value) : <String,dynamic>{};
  }

  static Future<Map<String,dynamic>> savePaymentCardSettings({
    required String cardNumber,
    required String cardholderName,
    required String cardColor,
    Uint8List? logoBytes,
    String? logoMime,
  }) async {
    final payload = <String,dynamic>{
      'action':'admin-save-payment-settings',
      'cardNumber':cardNumber,
      'cardholderName':cardholderName,
      'cardColor':cardColor,
    };
    if (logoBytes != null && logoMime != null) {
      payload['logoBase64'] = base64Encode(logoBytes);
      payload['logoMime'] = logoMime;
    }
    final data = await VoidcoreAuthService().commerceRequest(payload);
    final value = data['settings'];
    return value is Map ? Map<String,dynamic>.from(value) : <String,dynamic>{};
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
    String? receiptPath,
  }) async {
    await VoidcoreAuthService().commerceRequest({
      'action':'create-order', 'productId':item['id'], 'months':months,
      'fullName':fullName.trim(), 'email':email.trim(),
      'paymentMethod':paymentMethod,
      'receiptPath':receiptPath,
      'promoCode':promoCode,
    });
  }

  static Future<void> addCartOrder(
    List<Map<String,dynamic>> items, {
    required String fullName,
    required String email,
    required String promoCode,
    required String receiptPath,
  }) async {
    await VoidcoreAuthService().commerceRequest({
      'action':'create-cart-order',
      'items':items.map((entry) {
        final item=Map<String,dynamic>.from(entry['item'] as Map);
        return {
          'productId':item['id'],
          'months':item['type']=='coin'?0:int.parse(entry['period'].toString()),
          'quantity':(entry['quantity'] as num?)?.toInt() ?? 1,
        };
      }).toList(),
      'fullName':fullName.trim(),
      'email':email.trim(),
      'paymentMethod':'card_to_card',
      'promoCode':promoCode,
      'receiptPath':receiptPath,
    });
  }
}

class StorePage extends StatefulWidget {
  final String initialCategory;
  final bool showAppBar;
  const StorePage({super.key,this.initialCategory='Coins',this.showAppBar=true});
  @override State<StorePage> createState()=>_StorePageState();
}
class _StorePageState extends State<StorePage> {
  List<Map<String,dynamic>> items=[];
  bool loading=true;
  String? loadError;
  String category='Coins';
  final Map<String,String> selectedPeriods={};
  String _periodFor(Map<String,dynamic> item)=>selectedPeriods[(item['id']??item['name']).toString()]??'1';
  String activePlan='Free';
  DateTime? activePlanExpiresAt;
  int activePlanVolumeBytes=0;
  bool _isPlanDowngrade(Map<String,dynamic> item){
    final expires=activePlanExpiresAt;
    final targetVolume=(item['volumeBytes'] as num?)?.toInt() ?? 0;
    return item['type']!='coin' && expires!=null && expires.isAfter(DateTime.now()) &&
      activePlanVolumeBytes>0 && targetVolume>0 && activePlanVolumeBytes>targetVolume;
  }
  final List<Map<String,dynamic>> basket=[];

  @override
  void initState(){
    super.initState();
    category=widget.initialCategory;
    load();
  }

  Future<void> load() async {
    if (!mounted) return;
    setState(() { loading=true; loadError=null; });
    try {
      final v=await CommerceLocalStore.products();
      if(mounted) setState(() { items=v; });
      try{
        final entitlementResult=await VoidcoreAuthService().commerceRequest({'action':'entitlement'});
        final raw=entitlementResult['entitlement'];
        if(mounted && raw is Map){
          final entitlement=Map<String,dynamic>.from(raw);
          setState((){
            activePlan=(entitlement['plan_name']??'Free').toString();
            activePlanExpiresAt=DateTime.tryParse((entitlement['expires_at']??'').toString());
            activePlanVolumeBytes=(entitlement['volume_bytes'] as num?)?.toInt() ?? 0;
          });
        }
      }catch(_){
        // The server validates plan changes again at checkout.
      }
    } catch (error) {
      if(mounted) setState(() {
        loadError=error.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if(mounted) setState(() { loading=false; });
    }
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
        items:[{'item':Map<String,dynamic>.from(item),'period':selected,'cost':cost}],
        originalPrice:cost,
      ),
    ));
  }


  void addToBasket(Map<String,dynamic> item) {
    if(_isPlanDowngrade(item)){
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('Your $activePlan subscription is still active. You can buy ${item['name']} after it expires.')),
      );
      return;
    }
    final prices=item['prices'] as Map? ?? {};
    final isCoin=item['type']=='coin';
    final selected=isCoin?'1':_periodFor(item);
    final unitCost=isCoin?((item['price'] as num?)?.toInt()??0):((prices[selected] as num? ?? 0).toInt());
    if(unitCost<=0){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('The price for this plan has not been configured yet.')));
      return;
    }
    setState((){
      final existingIndex=isCoin?basket.indexWhere((entry)=>
        entry['item']['type']=='coin' && entry['item']['id']==item['id']): -1;
      if(existingIndex>=0){
        final existing=basket[existingIndex];
        final quantity=((existing['quantity'] as num?)?.toInt()??1)+1;
        existing['quantity']=quantity;
        existing['cost']=(existing['unitCost'] as int)*quantity;
      }else{
        basket.add({
          'item':Map<String,dynamic>.from(item),'period':selected,
          'unitCost':unitCost,'quantity':1,'cost':unitCost,
        });
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('${item['name']} added to basket')));
  }

  Future<void> openBasket() async {
    await showModalBottomSheet<void>(
      context:context,
      isScrollControlled:true,
      showDragHandle:true,
      builder:(sheetContext)=>StatefulBuilder(
        builder:(sheetContext,setSheetState)=>SafeArea(
        child:Padding(
          padding:const EdgeInsets.fromLTRB(18,8,18,22),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Your basket (${basket.fold<int>(0,(sum,entry)=>sum+((entry['quantity'] as num?)?.toInt()??1))})',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900)),
            const SizedBox(height:12),
            if(basket.isEmpty)const Padding(padding:EdgeInsets.all(18),child:Text('Your basket is empty.')),
            for(var i=0;i<basket.length;i++)...[
              ListTile(
                contentPadding:EdgeInsets.zero,
                title:Text(basket[i]['item']['name'].toString(),style:const TextStyle(fontWeight:FontWeight.w800)),
                subtitle:Text('${basket[i]['item']['volume']??'${CommerceLocalStore.formatCount(basket[i]['item']['amount'])} VCoins'} · ${basket[i]['item']['type']=='coin'?'VCoin package':periodName(basket[i]['period'])} · ${money(basket[i]['cost'])}'),
                trailing:basket[i]['item']['type']=='coin'
                  ?SizedBox(width:138,child:Directionality(
                    textDirection:TextDirection.ltr,
                    child:Row(mainAxisAlignment:MainAxisAlignment.end,children:[
                      IconButton(
                        visualDensity:VisualDensity.compact,
                        tooltip:'Decrease quantity',
                        onPressed:()=>setSheetState(()=>setState((){
                          final quantity=((basket[i]['quantity'] as num?)?.toInt()??1)-1;
                          if(quantity<=0){basket.removeAt(i);}else{
                            basket[i]['quantity']=quantity;
                            basket[i]['cost']=(basket[i]['unitCost'] as int)*quantity;
                          }
                        })),
                        icon:const Icon(Icons.remove_circle_outline_rounded),
                      ),
                      SizedBox(width:25,child:Text('${basket[i]['quantity']??1}',textAlign:TextAlign.center,style:const TextStyle(fontWeight:FontWeight.w900))),
                      IconButton(
                        visualDensity:VisualDensity.compact,
                        tooltip:'Increase quantity',
                        onPressed:((basket[i]['quantity'] as num?)?.toInt()??1)>=99
                          ?null
                          :()=>setSheetState(()=>setState((){
                            final quantity=((basket[i]['quantity'] as num?)?.toInt()??1)+1;
                            basket[i]['quantity']=quantity;
                            basket[i]['cost']=(basket[i]['unitCost'] as int)*quantity;
                          })),
                        icon:const Icon(Icons.add_circle_outline_rounded),
                      ),
                    ]),
                  ))
                  :IconButton(icon:const Icon(Icons.delete_outline_rounded),onPressed:()=>setSheetState(()=>setState(()=>basket.removeAt(i)))),
              ),
            ],
            if(basket.isNotEmpty)...[
              const Divider(height:20),
              Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
                const Text('Subtotal',style:TextStyle(fontWeight:FontWeight.w700)),
                Text(money(basket.fold<int>(0,(sum,entry)=>sum+(entry['cost'] as num).toInt())),style:const TextStyle(fontWeight:FontWeight.w900)),
              ]),
              const SizedBox(height:12),
              SizedBox(width:double.infinity,child:FilledButton.icon(
                onPressed:() async {
                  final selected=List<Map<String,dynamic>>.from(basket.map((e)=>Map<String,dynamic>.from(e)));
                  final subtotal=selected.fold<int>(0,(sum,entry)=>sum+(entry['cost'] as num).toInt());
                  Navigator.pop(sheetContext);
                  final completed=await Navigator.of(context).push<bool>(MaterialPageRoute(
                    builder:(_)=>CheckoutPage(items:selected,originalPrice:subtotal),
                  ));
                  if(completed==true && mounted)setState(()=>basket.clear());
                },
                icon:const Icon(Icons.lock_outline_rounded),
                label:const Text('Check out'),
              )),
            ],
          ]),
        ),
      ),
      ),
    );
  }

  String periodName(String value)=>switch(value){'1'=>'Monthly','3'=>'3 Months','6'=>'6 Months',_=>'Yearly'};

  @override Widget build(BuildContext context){
    final theme=Theme.of(context);final scheme=theme.colorScheme;
    final shown=items.where((e)=>e['enabled']!=false&&(category=='All'||(category=='Coins'?e['type']=='coin':(e['type']=='sub'||e['type']=='subscription')))).toList();
    shown.sort((a,b){
      final aCoin=a['type']=='coin';
      final bCoin=b['type']=='coin';
      if(aCoin!=bCoin)return aCoin?-1:1;
      if(aCoin)return ((a['amount'] as num?)??0).compareTo((b['amount'] as num?)??0);
      return (a['name']??'').toString().compareTo((b['name']??'').toString());
    });
    return Scaffold(appBar:widget.showAppBar?AppBar(title:const Text('VOIDCORE Store'),actions:[IconButton(onPressed:openBasket,icon:Stack(clipBehavior:Clip.none,children:[const Icon(Icons.shopping_basket_outlined),if(basket.isNotEmpty)Positioned(right:-7,top:-7,child:Container(padding:const EdgeInsets.all(3),decoration:const BoxDecoration(color:Color(0xFF9B6BFF),shape:BoxShape.circle),child:Text('${basket.fold<int>(0,(sum,entry)=>sum+((entry['quantity'] as num?)?.toInt()??1))}',style:const TextStyle(color:Colors.white,fontSize:10,fontWeight:FontWeight.w900))))])),IconButton(onPressed:load,icon:const Icon(Icons.refresh_rounded))]):null,
      body:loading?const Center(child:CircularProgressIndicator()):loadError!=null
        ?Center(child:Padding(padding:const EdgeInsets.all(28),child:Column(mainAxisSize:MainAxisSize.min,children:[
            const Icon(Icons.cloud_off_rounded,size:42),
            const SizedBox(height:12),
            const Text('Could not load Store',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),
            const SizedBox(height:8),
            Text(loadError!,textAlign:TextAlign.center,style:TextStyle(color:scheme.onSurfaceVariant)),
            const SizedBox(height:16),
            FilledButton.icon(onPressed:load,icon:const Icon(Icons.refresh_rounded),label:const Text('Try again')),
          ])))
        :ListView(padding:const EdgeInsets.all(16),children:[
        Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),gradient:const LinearGradient(colors:[Color(0xFF211637),Color(0xFF39205F)])),child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('VOIDCORE STORE',style:TextStyle(color:Colors.white70,fontWeight:FontWeight.w800,letterSpacing:1.4)),SizedBox(height:8),Text('Upgrade your experience',style:TextStyle(color:Colors.white,fontSize:23,fontWeight:FontWeight.w900)),Text('VCoin packages and plans',style:TextStyle(color:Colors.white70))])),
        if(!widget.showAppBar)Align(alignment:Alignment.centerRight,child:Padding(padding:const EdgeInsets.only(top:8),child:OutlinedButton.icon(onPressed:openBasket,icon:const Icon(Icons.shopping_basket_outlined),label:Text('Basket (${basket.fold<int>(0,(sum,entry)=>sum+((entry['quantity'] as num?)?.toInt()??1))})')))),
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
                    FilledButton.icon(onPressed:()=>addToBasket(item),icon:const Icon(Icons.add_shopping_cart_rounded),label:const Text('Add to basket')),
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
                      onPressed:_isPlanDowngrade(item)?null:()=>addToBasket(item),
                      icon:Icon(_isPlanDowngrade(item)?Icons.lock_clock_rounded:Icons.add_shopping_cart_rounded),
                      label:Text(_isPlanDowngrade(item)?'Available after current plan expires':'Add to basket'),
                    )),
                  ]),
            ),
            ),
          ),
        ],
        if(shown.isEmpty)const Padding(padding:EdgeInsets.all(24),child:Text('No products available.',textAlign:TextAlign.center)),
        const SizedBox(height:16),
      ]));
  }
  String periodLabel(String value)=>switch(value){'1'=>'Monthly','3'=>'3 Months','6'=>'6 Months',_=>'Yearly'};
}

class CheckoutPage extends StatefulWidget {
  final List<Map<String,dynamic>> items;
  final int originalPrice;

  const CheckoutPage({
    super.key,
    required this.items,
    required this.originalPrice,
  });

  Map<String,dynamic> get item => Map<String,dynamic>.from(items.first['item'] as Map);
  int get months => item['type']=='coin'?0:int.tryParse(items.first['period'].toString())??0;

  @override
  State<CheckoutPage> createState()=>_CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  final _nameController=TextEditingController();
  final _emailController=TextEditingController();
  final _promoController=TextEditingController();
  Uint8List? _receiptBytes;
  String? _receiptName;
  String? _receiptMime;
  String _paymentMethod='card_to_card';
  int _walletBalance=0;
  bool _walletLoading=true;
  int _discount=0;
  bool _promoApplied=false;
  bool _submitting=false;
  Map<String,dynamic> _paymentCardSettings={};
  bool _paymentCardLoading=true;

  @override
  void initState(){
    super.initState();
    if(widget.items.length==1 && widget.item['type']!='coin') _loadWallet(); else _walletLoading=false;
    _loadPaymentCardSettings();
  }

  Future<void> _loadPaymentCardSettings() async {
    try {
      final settings=await CommerceLocalStore.paymentCardSettings();
      if(mounted)setState(()=>_paymentCardSettings=settings);
    } catch (_) {
      // The order form remains usable only after valid card details are available.
    } finally {
      if(mounted)setState(()=>_paymentCardLoading=false);
    }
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

  Future<void> _pickReceipt() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
      );
      if (file == null) return;
      final fileLength = await file.length();
      if (fileLength == null || fileLength <= 0) throw Exception('Could not read the selected image.');
      if (fileLength > 5 * 1024 * 1024) throw Exception('Receipt image must be 5 MB or smaller.');
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) throw Exception('Could not read the selected image.');
      final ext = (file.extension ?? '').toLowerCase();
      final mime = switch (ext) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => '',
      };
      if (mime.isEmpty) throw Exception('Choose a JPG, PNG, or WEBP image.');
      if (mounted) setState(() {
        _receiptBytes = bytes;
        _receiptName = file.name;
        _receiptMime = mime;
      });
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not select receipt: $error')),
      );
    }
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
    final emailParts=email.split('@');
    if(emailParts.length!=2 || emailParts.first.isEmpty ||
       !emailParts.last.contains('.') || emailParts.last.startsWith('.') ||
       emailParts.last.endsWith('.')){
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Enter a valid email address.')),
      );
      return;
    }
    if(_paymentMethod=='card_to_card' && (_paymentCardSettings['card_number']??'').toString().replaceAll(RegExp(r'\D'),'').length!=16){
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Card-to-Card payment details are not configured yet. Please contact support.')),
      );
      return;
    }
    if(_paymentMethod=='card_to_card' && _receiptBytes==null){
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Upload the bank transfer receipt image.')),
      );
      return;
    }
    setState(()=>_submitting=true);
    try{
      final user=await VoidcoreAuthService().currentUser();
      final ownerId=(user?['id']??'').toString();
      if (_paymentMethod=='card_to_card' && ownerId.isEmpty) throw Exception('Sign in to upload a payment receipt.');
      String? receiptPath;
      if (_paymentMethod=='card_to_card') {
        final safeName = (_receiptName ?? 'receipt').replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
        receiptPath = '$ownerId/${DateTime.now().microsecondsSinceEpoch}_$safeName';
        await VoidcoreAuthService().uploadPaymentReceipt(receiptPath, _receiptBytes!, _receiptMime!);
      }
      final isCartCheckout=widget.items.length>1 ||
        widget.items.any((entry)=>((entry['quantity'] as num?)?.toInt()??1)>1);
      final canUseVcoin=widget.items.length==1 &&
        widget.item['type']=='subscription' &&
        ((widget.items.first['quantity'] as num?)?.toInt()??1)==1;
      if(_paymentMethod=='buy_with_vcoin' && !canUseVcoin){
        throw Exception('VCoin payment is only available for a single subscription purchase.');
      }
      if(isCartCheckout){
        if(_paymentMethod!='card_to_card') throw Exception('For a multi-item basket, use Card to Card payment.');
        await CommerceLocalStore.addCartOrder(
          widget.items,
          fullName:fullName,
          email:email,
          promoCode:_promoApplied?_promoController.text.trim():'',
          receiptPath:receiptPath!,
        );
      }else{
        await CommerceLocalStore.addOrder(
          widget.item,
          widget.months,
          ownerId,
          fullName:fullName,
          email:email,
          paymentMethod:_paymentMethod,
          discount:_discount,
          finalPrice:total,
          promoCode:_promoApplied?_promoController.text.trim():null,
          receiptPath:receiptPath,
        );
      }
      if(!mounted)return;
      await showDialog<void>(
        context:context,
        builder:(dialogContext)=>AlertDialog(
          icon:const Icon(Icons.receipt_long_rounded,size:34),
          title:Text(_paymentMethod=='buy_with_vcoin'?'Payment successful':'Order created'),
          content:Text(_paymentMethod=='buy_with_vcoin'
            ? 'Payment completed successfully. ${((total+999)~/1000)} VCoins were deducted from your wallet and your plan is active.'
            : 'Your order and payment receipt have been submitted. Payment status: Awaiting admin confirmation. Your plan or VCoins will be delivered after an administrator verifies the transfer.'),
          actions:[
            FilledButton(
              onPressed:()=>Navigator.pop(dialogContext),
              child:const Text('Done'),
            ),
          ],
        ),
      );
      if(mounted)Navigator.pop(context,true);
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
      appBar:AppBar(title:Text(widget.items.length>1?'Checkout · ${widget.items.length} items':'Checkout')),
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
              for(final entry in widget.items)...[
                Builder(builder:(context){
                  final product=Map<String,dynamic>.from(entry['item'] as Map);
                  final period=product['type']=='coin'?'VCoin package':switch(entry['period'].toString()){
                    '1'=>'Monthly','3'=>'3 Months','6'=>'6 Months',_=>'Yearly',
                  };
                  return Padding(
                    padding:const EdgeInsets.only(bottom:10),
                    child:Row(children:[
                      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                        Text(product['name'].toString(),style:const TextStyle(fontWeight:FontWeight.w800,fontSize:15)),
                        Text('${period}${((entry['quantity'] as num?)?.toInt()??1)>1?' · ×${entry['quantity']}':''}',style:TextStyle(color:scheme.onSurfaceVariant,fontSize:12)),
                      ])),
                      Text(_money((entry['cost'] as num).toInt()),style:const TextStyle(fontWeight:FontWeight.w700)),
                    ]),
                  );
                }),
              ],
              const SizedBox(height:4),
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
              if(widget.items.length==1 && widget.item['type']!='coin' && ((widget.items.first['quantity'] as num?)?.toInt()??1)==1)...[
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
                if(_paymentCardLoading)
                  const Padding(
                    padding:EdgeInsets.all(12),
                    child:Center(child:CircularProgressIndicator()),
                  )
                else if((_paymentCardSettings['card_number']??'').toString().isNotEmpty)
                  _BankCardVisual(
                    cardNumber:(_paymentCardSettings['card_number']??'').toString(),
                    cardholderName:(_paymentCardSettings['cardholder_name']??'').toString(),
                    cardColor:(_paymentCardSettings['card_color']??'#5B21B6').toString(),
                    bankLogoUrl:_paymentCardSettings['bank_logo_url']?.toString(),
                  )
                else
                  Container(
                    width:double.infinity,
                    padding:const EdgeInsets.all(14),
                    decoration:BoxDecoration(
                      color:scheme.errorContainer.withValues(alpha:.35),
                      borderRadius:BorderRadius.circular(14),
                    ),
                    child:const Text('Card-to-Card payment details are not configured yet. Please contact support.'),
                  ),
                const SizedBox(height:14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(alpha:.45),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: scheme.outlineVariant.withValues(alpha:.55)),
                  ),
                  child: Row(children:[
                    Icon(_receiptBytes==null?Icons.add_photo_alternate_outlined:Icons.image_rounded,color:scheme.primary,size:25),
                    const SizedBox(width:10),
                    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      Text(_receiptName??'Payment receipt image',style:const TextStyle(fontWeight:FontWeight.w800)),
                      Text(_receiptBytes==null?'JPG, PNG or WEBP · Max 5 MB':'Receipt attached and ready to upload',style:Theme.of(context).textTheme.bodySmall?.copyWith(color:scheme.onSurfaceVariant)),
                    ])),
                    if(_receiptBytes!=null) IconButton(
                      tooltip:'Remove receipt',
                      onPressed:_submitting?null:()=>setState(()=>_receiptBytes=null),
                      icon:const Icon(Icons.close_rounded),
                    ),
                    OutlinedButton.icon(
                      onPressed:_submitting?null:_pickReceipt,
                      icon:const Icon(Icons.upload_file_rounded,size:18),
                      label:Text(_receiptBytes==null?'Upload':'Change'),
                    ),
                  ]),
                ),
                const SizedBox(height:8),
                Text('Upload your transfer receipt. An administrator will verify the payment before activating the plan or adding VCoins.',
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

Color _bankCardColor(String hex) {
  final clean=hex.replaceFirst('#','');
  final value=int.tryParse(clean,radix:16)??0x5B21B6;
  return Color(0xFF000000|value);
}

class _BankCardVisual extends StatelessWidget {
  final String cardNumber;
  final String cardholderName;
  final String cardColor;
  final String? bankLogoUrl;
  final Uint8List? logoBytes;
  const _BankCardVisual({
    required this.cardNumber,
    required this.cardholderName,
    required this.cardColor,
    this.bankLogoUrl,
    this.logoBytes,
  });

  @override
  Widget build(BuildContext context) {
    final base=_bankCardColor(cardColor);
    final digits=cardNumber.replaceAll(RegExp(r'\D'),'');
    final grouped=digits.replaceAllMapped(RegExp(r'.{4}'),(match)=>'${match.group(0)} ').trim();
    return AspectRatio(
      aspectRatio:1.72,
      child:Container(
        width:double.infinity,
        padding:const EdgeInsets.all(18),
        decoration:BoxDecoration(
          borderRadius:BorderRadius.circular(22),
          gradient:LinearGradient(
            begin:Alignment.topLeft,
            end:Alignment.bottomRight,
            colors:[Color.lerp(base,Colors.white,.18)!,base,Color.lerp(base,Colors.black,.30)!],
          ),
          boxShadow:[BoxShadow(color:base.withValues(alpha:.24),blurRadius:18,offset:const Offset(0,8))],
        ),
        child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,
          children:[
            Row(children:[
              const Expanded(child:Text('VOIDCORE  •  CARD TO CARD',style:TextStyle(color:Colors.white70,fontSize:10,fontWeight:FontWeight.w800,letterSpacing:1.1))),
              Container(
                width:58,height:42,
                padding:const EdgeInsets.all(5),
                decoration:BoxDecoration(color:Colors.white.withValues(alpha:.92),borderRadius:BorderRadius.circular(9)),
                child:logoBytes!=null
                  ?Image.memory(logoBytes!,fit:BoxFit.contain)
                  :((bankLogoUrl??'').isNotEmpty
                    ?Image.network(bankLogoUrl!,fit:BoxFit.contain,errorBuilder:(_,__,___)=>const Icon(Icons.account_balance_rounded,color:Colors.black54))
                    :const Icon(Icons.account_balance_rounded,color:Colors.black54)),
              ),
            ]),
            const Spacer(),
            FittedBox(
              fit:BoxFit.scaleDown,
              alignment:Alignment.centerLeft,
              child:Text(grouped.isEmpty?'0000 0000 0000 0000':grouped,
                style:const TextStyle(color:Colors.white,fontSize:21,fontWeight:FontWeight.w700,letterSpacing:1.5)),
            ),
            const SizedBox(height:12),
            Text('CARDHOLDER',style:TextStyle(color:Colors.white.withValues(alpha:.65),fontSize:9,fontWeight:FontWeight.w800,letterSpacing:1.2)),
            const SizedBox(height:3),
            Text(cardholderName.isEmpty?'CARDHOLDER NAME':cardholderName,
              maxLines:1,overflow:TextOverflow.ellipsis,
              style:const TextStyle(color:Colors.white,fontSize:13,fontWeight:FontWeight.w800,letterSpacing:.6)),
          ],
        ),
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
class _AdminCommercePageState extends State<AdminCommercePage> {
  List<Map<String,dynamic>> items = [];
  List<Map<String,dynamic>> orders = [];
  List<Map<String,dynamic>> payments = [];
  List<Map<String,dynamic>> wallets = [];
  List<Map<String,dynamic>> plans = [];
  Map<String,dynamic> paymentSettings = {};
  bool loading = true;
  String? loadError;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; loadError = null; });
    try {
      switch (widget.section) {
        case 'Store':
          items = await CommerceLocalStore.adminProducts();
          items.sort((a,b){
            final aCoin=a['type']=='coin';
            final bCoin=b['type']=='coin';
            if(aCoin!=bCoin)return aCoin?-1:1;
            if(aCoin)return ((a['amount'] as num?)??0).compareTo((b['amount'] as num?)??0);
            return (a['name']??'').toString().compareTo((b['name']??'').toString());
          });
          paymentSettings = await CommerceLocalStore.paymentCardSettings();
          break;
        case 'Orders':
          orders = await CommerceLocalStore.adminRecords(CommerceLocalStore.ordersKey);
          break;
        case 'Payments':
          payments = await CommerceLocalStore.adminRecords(CommerceLocalStore.paymentsKey);
          break;
        case 'VCoin Management':
          wallets = await CommerceLocalStore.adminWallets();
          break;
        case 'Plans':
          plans = await CommerceLocalStore.adminPlans();
          break;
      }
    } catch (error) {
      loadError = error.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String money(dynamic value) {
    final amount = (value as num?)?.toInt() ?? 0;
    return amount <= 0 ? 'Not set' : '${amount.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')} T';
  }

  String get sectionDescription => switch(widget.section) {
    'Orders' => 'Review incoming orders, payment status, and uploaded receipts.',
    'Payments' => 'Monitor transaction records and payment status.',
    'Store' => 'Manage VCoin packages, subscription products, and card-to-card details.',
    'Plans' => 'Review subscription tiers and billing options.',
    'VCoin Management' => 'Manage user balances with a complete adjustment history.',
    _ => 'Manage VOIDCORE commerce settings.',
  };

  IconData get sectionIcon => switch(widget.section) {
    'Orders' => Icons.receipt_long_rounded,
    'Payments' => Icons.payments_rounded,
    'Store' => Icons.storefront_rounded,
    'Plans' => Icons.workspace_premium_rounded,
    'VCoin Management' => Icons.toll_rounded,
    _ => Icons.dashboard_customize_rounded,
  };

  Color get sectionAccent => switch(widget.section) {
    'Orders' => const Color(0xFFE58A42),
    'Payments' => const Color(0xFF16A6A1),
    'Store' => const Color(0xFF9B6BFF),
    'Plans' => const Color(0xFF4C9B78),
    'VCoin Management' => const Color(0xFFD7A93A),
    _ => const Color(0xFF8B5CF6),
  };

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Row(children: [
          Container(
            width:42,height:42,
            decoration:BoxDecoration(color:sectionAccent.withValues(alpha:.14),borderRadius:BorderRadius.circular(14)),
            child:Icon(sectionIcon,color:sectionAccent),
          ),
          const SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(widget.section,style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900)),
            Text(sectionDescription,style:Theme.of(context).textTheme.bodySmall?.copyWith(color:Theme.of(context).colorScheme.onSurfaceVariant),maxLines:2,overflow:TextOverflow.ellipsis),
          ])),
          IconButton.filledTonal(
            onPressed:load,
            tooltip:'Refresh',
            style:IconButton.styleFrom(foregroundColor:sectionAccent),
            icon:const Icon(Icons.refresh_rounded),
          ),
        ]),
      ),
      Expanded(
        child: loading
          ? const Center(child: CircularProgressIndicator())
          : loadError != null
            ? Center(child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.cloud_off_rounded, size: 38),
                  const SizedBox(height: 10),
                  Text(loadError!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton.icon(onPressed: load, icon: const Icon(Icons.refresh_rounded), label: const Text('Try again')),
                ]),
              ))
            : switch (widget.section) {
                'Store' => storeBody(),
                'Orders' => ordersBody(),
                'Payments' => recordsBody(payments),
                'VCoin Management' => walletBody(),
                'Plans' => plansBody(),
                _ => storeBody(),
              },
      ),
    ]);
  }

  Widget storeBody() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text('Card-to-Card payment details', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
      const Text('Configure the destination card shown to customers during checkout. Only the card number, cardholder name, bank logo, and card color are displayed.'),
      const SizedBox(height:10),
      Card(
        clipBehavior:Clip.antiAlias,
        child:Padding(
          padding:const EdgeInsets.all(14),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            if((paymentSettings['card_number']??'').toString().isNotEmpty)
              _BankCardVisual(
                cardNumber:paymentSettings['card_number'].toString(),
                cardholderName:(paymentSettings['cardholder_name']??'').toString(),
                cardColor:(paymentSettings['card_color']??'#5B21B6').toString(),
                bankLogoUrl:paymentSettings['bank_logo_url']?.toString(),
              )
            else
              const Padding(
                padding:EdgeInsets.symmetric(vertical:16),
                child:Text('No destination card has been configured yet.'),
              ),
            const SizedBox(height:10),
            FilledButton.icon(
              onPressed:editPaymentCardSettings,
              icon:const Icon(Icons.credit_card_rounded),
              label:Text((paymentSettings['card_number']??'').toString().isEmpty?'Set up payment card':'Edit payment card'),
            ),
          ]),
        ),
      ),
      const SizedBox(height:20),
      Text('Product management', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
      const Text('Manage product names, pricing, quotas, and availability. Changes are saved to the server.'),
      const SizedBox(height: 12),
      if (items.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No products found.')),
      for (final item in items)
        Card(child: ListTile(
          leading: Icon(item['type'] == 'coin' ? Icons.toll_rounded : Icons.workspace_premium_rounded),
          title: Text(item['name'].toString()),
          subtitle: Text(item['type'] == 'coin'
            ? '${CommerceLocalStore.formatCount(item['amount'])} VCoins · ${money(item['price'])}'
            : '${item['volume']} · ${(item['prices'] as Map).entries.map((e) => '${e.key}M ${money(e.value)}').join(' / ')}'),
          trailing: PopupMenuButton<String>(
            onSelected: (value) => value == 'edit' ? edit(item) : toggle(item),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'toggle', child: Text('Enable / disable')),
            ],
          ),
        )),
    ],
  );

  Future<void> editPaymentCardSettings() async {
    final number=TextEditingController(text:(paymentSettings['card_number']??'').toString());
    final holder=TextEditingController(text:(paymentSettings['cardholder_name']??'').toString());
    var selectedColor=(paymentSettings['card_color']??'#5B21B6').toString();
    Uint8List? logoBytes;
    String? logoMime;
    String? logoName;
    final colors=const ['#5B21B6','#6D28D9','#2563EB','#0F766E','#0F172A','#B45309'];
    final ok=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>StatefulBuilder(
        builder:(dialogContext,setDialog)=>AlertDialog(
          title:const Text('Card-to-Card settings'),
          content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
            TextField(
              controller:number,
              keyboardType:TextInputType.number,
              maxLength:19,
              decoration:const InputDecoration(
                labelText:'16-digit card number',
                hintText:'0000 0000 0000 0000',
                prefixIcon:Icon(Icons.credit_card_rounded),
              ),
            ),
            TextField(
              controller:holder,
              textCapitalization:TextCapitalization.words,
              decoration:const InputDecoration(
                labelText:'Cardholder name',
                prefixIcon:Icon(Icons.person_outline_rounded),
              ),
            ),
            const SizedBox(height:14),
            Align(alignment:Alignment.centerLeft,child:Text('Card color',style:Theme.of(context).textTheme.titleSmall)),
            const SizedBox(height:8),
            Wrap(spacing:10,runSpacing:10,children:[
              for(final color in colors)
                InkWell(
                  onTap:()=>setDialog(()=>selectedColor=color),
                  borderRadius:BorderRadius.circular(30),
                  child:Container(
                    width:36,height:36,
                    decoration:BoxDecoration(
                      color:_bankCardColor(color),
                      shape:BoxShape.circle,
                      border:Border.all(
                        color:selectedColor==color?Theme.of(context).colorScheme.onSurface:Colors.transparent,
                        width:3,
                      ),
                    ),
                    child:selectedColor==color?const Icon(Icons.check_rounded,color:Colors.white,size:18):null,
                  ),
                ),
            ]),
            const SizedBox(height:14),
            if(logoBytes!=null)
              ClipRRect(borderRadius:BorderRadius.circular(12),child:Image.memory(logoBytes!,height:64,width:100,fit:BoxFit.contain))
            else if((paymentSettings['bank_logo_url']??'').toString().isNotEmpty)
              ClipRRect(borderRadius:BorderRadius.circular(12),child:Image.network(paymentSettings['bank_logo_url'].toString(),height:64,width:100,fit:BoxFit.contain,errorBuilder:(_,__,___)=>const Icon(Icons.account_balance_rounded,size:34)))
            else
              const Icon(Icons.account_balance_rounded,size:34),
            const SizedBox(height:8),
            OutlinedButton.icon(
              onPressed:() async {
                final file=await FilePicker.pickFile(
                  type:FileType.custom,
                  allowedExtensions:const ['jpg','jpeg','png','webp'],
                );
                if(file==null)return;
                final length=await file.length();
                if(length==null||length<=0||length>2*1024*1024){
                  if(dialogContext.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Bank logo must be a valid image up to 2 MB.')));
                  return;
                }
                final ext=(file.extension??'').toLowerCase();
                final mime=switch(ext){
                  'jpg'||'jpeg'=>'image/jpeg',
                  'png'=>'image/png',
                  'webp'=>'image/webp',
                  _=>'',
                };
                if(mime.isEmpty)return;
                final bytes=await file.readAsBytes();
                if(bytes.isEmpty)return;
                setDialog((){
                  logoBytes=bytes;
                  logoMime=mime;
                  logoName=file.name;
                });
              },
              icon:const Icon(Icons.upload_rounded),
              label:Text(logoName??'Upload bank logo'),
            ),
            const SizedBox(height:4),
            Text('JPG, PNG or WEBP · Maximum 2 MB',style:Theme.of(context).textTheme.bodySmall),
          ])),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
            FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Save')),
          ],
        ),
      ),
    );
    final cardNumber=number.text.replaceAll(RegExp(r'\D'),'');
    final cardholder=holder.text.trim();
    number.dispose();
    holder.dispose();
    if(ok!=true)return;
    if(cardNumber.length!=16||cardholder.length<2){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Enter a valid 16-digit card number and cardholder name.')));
      return;
    }
    try{
      final saved=await CommerceLocalStore.savePaymentCardSettings(
        cardNumber:cardNumber,
        cardholderName:cardholder,
        cardColor:selectedColor,
        logoBytes:logoBytes,
        logoMime:logoMime,
      );
      if(mounted){
        setState(()=>paymentSettings=saved);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Card-to-Card settings saved.')));
      }
    }catch(error){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not save payment card: $error')));
    }
  }

  Future<void> toggle(Map<String,dynamic> item) async {
    final next = items.map((entry) => entry['id'] == item['id']
      ? ({...entry, 'enabled': entry['enabled'] != true})
      : entry).toList();
    try {
      await CommerceLocalStore.save(next);
      if (mounted) setState(() => items = next);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not update product: $error')));
    }
  }

  Future<void> edit(Map<String,dynamic> item) async {
    final name = TextEditingController(text: item['name'].toString());
    final amount = TextEditingController(text: (item['amount'] ?? '').toString());
    final volume = TextEditingController(text: (item['volume'] ?? '').toString());
    final price = TextEditingController(text: (item['price'] ?? 0).toString());
    final bonus = TextEditingController(text: (item['bonus'] ?? 0).toString());
    final prices = Map<String,dynamic>.from(item['prices'] as Map? ?? {});
    final coin = item['type'] == 'coin';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Edit ${item['name']}'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
          if (coin) ...[
            TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'VCoin amount')),
            TextField(controller: bonus, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Bonus VCoins')),
            TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Price (Toman)')),
          ] else ...[
            TextField(controller: volume, decoration: const InputDecoration(labelText: 'Volume')),
            for (final period in const [('1','Monthly'),('3','3 Months'),('6','6 Months'),('12','Yearly')])
              TextField(
                key: ValueKey(period.$1),
                controller: TextEditingController(text: (prices[period.$1] ?? 0).toString()),
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: '${period.$2} price (Toman)'),
                onChanged: (value) => prices[period.$1] = int.tryParse(value) ?? 0,
              ),
          ],
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    final next = items.map((entry) {
      if (entry['id'] != item['id']) return entry;
      final updated = Map<String,dynamic>.from(entry)..['name'] = name.text.trim();
      if (coin) {
        updated['amount'] = int.tryParse(amount.text) ?? entry['amount'];
        updated['bonus'] = int.tryParse(bonus.text) ?? 0;
        updated['price'] = int.tryParse(price.text) ?? 0;
      } else {
        updated['volume'] = volume.text.trim();
        updated['prices'] = prices;
      }
      return updated;
    }).toList();
    try {
      await CommerceLocalStore.save(next);
      if (mounted) setState(() => items = next);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save product: $error')));
    }
  }

  Widget recordsBody(List<Map<String,dynamic>> records) => records.isEmpty
    ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No payment records yet.')))
    : ListView(padding: const EdgeInsets.all(16), children: [
        for (final record in records)
          Card(
            shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(17)),
            child:ListTile(
              leading:Container(width:42,height:42,decoration:BoxDecoration(color:const Color(0xFF16A6A1).withValues(alpha:.13),borderRadius:BorderRadius.circular(13)),child:const Icon(Icons.payments_rounded,color:Color(0xFF16A6A1))),
              title: Text((record['product'] ?? record['id']).toString(),style:const TextStyle(fontWeight:FontWeight.w800)),
              subtitle: Text('${record['id']} · ${money(record['price'])} · ${record['status']} · ${record['paymentReference'] ?? ''}'),
              trailing:IconButton(tooltip:'Delete payment',icon:const Icon(Icons.delete_outline_rounded,color:Color(0xFFEF5350)),onPressed:()=>_deletePayment(record)),
            ),
          ),
      ]);

  Widget ordersBody() => orders.isEmpty
    ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No orders yet.')))
    : ListView(padding: const EdgeInsets.all(16), children: [
        for (final order in orders)
          Card(child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children:[
                Expanded(child:Text((order['product'] ?? 'Order').toString(),style:const TextStyle(fontWeight:FontWeight.w900,fontSize:16))),
                IconButton(tooltip:'Delete order',onPressed:()=>_deleteOrder(order),icon:const Icon(Icons.delete_outline_rounded,color:Color(0xFFEF5350))),
              ]),
              const SizedBox(height: 5),
              Text('${order['id']} · ${money(order['price'])}'),
              Text('${order['paymentMethod']} · ${order['paymentStatus'] ?? order['status']}'),
              if ((order['paymentReference'] ?? '').toString().isNotEmpty)
                SelectableText('Reference: ${order['paymentReference']}'),
              if ((order['receiptUrl'] ?? '').toString().isNotEmpty) ...[
                const SizedBox(height:8),
                Align(
                  alignment:Alignment.centerLeft,
                  child:OutlinedButton.icon(
                    onPressed:()=>_showReceipt(order['receiptUrl'].toString()),
                    icon:const Icon(Icons.receipt_long_rounded),
                    label:const Text('View payment receipt'),
                  ),
                ),
              ],
              if ((order['fullName'] ?? '').toString().isNotEmpty)
                Text('${order['fullName']} · ${order['email']}'),
              if (order['paymentMethod'] == 'card_to_card' && order['paymentStatus'] == 'Awaiting payment') ...[
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    onPressed: () => _review(order, 'reject'),
                    icon: const Icon(Icons.close_rounded),
                    label: const Text('Reject'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                  )),
                  const SizedBox(width: 8),
                  Expanded(child: FilledButton.icon(
                    onPressed: () => _review(order, 'approve'),
                    icon: const Icon(Icons.check_circle_rounded),
                    label: const Text('Confirm'),
                  )),
                ]),
              ],
            ]),
          )),
      ]);

  Future<bool> _confirmDelete({required String title,required String message}) async {
    return await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        icon:const Icon(Icons.delete_forever_rounded,color:Color(0xFFEF5350)),
        title:Text(title),
        content:Text(message),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
          FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:const Color(0xFFDC4444),foregroundColor:Colors.white),onPressed:()=>Navigator.pop(dialogContext,true),icon:const Icon(Icons.delete_outline_rounded),label:const Text('Delete')),
        ],
      ),
    )??false;
  }

  Future<void> _deleteOrder(Map<String,dynamic> order) async {
    final id=(order['id']??'').toString();
    if(id.isEmpty)return;
    final confirmed=await _confirmDelete(title:'Delete this order?',message:'This permanently deletes the order and its linked payment record. The uploaded receipt file will also be removed.');
    if(!confirmed)return;
    try{
      await CommerceLocalStore.deleteAdminOrder(id);
      if(!mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Order and linked payment deleted.')));
      await load();
    }catch(error){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not delete order: $error')));}
  }

  Future<void> _deletePayment(Map<String,dynamic> payment) async {
    final id=(payment['paymentId']??'').toString();
    if(id.isEmpty)return;
    final confirmed=await _confirmDelete(title:'Delete this payment?',message:'This permanently deletes only this payment record. The related order will remain.');
    if(!confirmed)return;
    try{
      await CommerceLocalStore.deleteAdminPayment(id);
      if(!mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Payment record deleted.')));
      await load();
    }catch(error){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not delete payment: $error')));}
  }

  Future<void> _showReceipt(String url) async {
    await showDialog<void>(
      context:context,
      barrierColor:Colors.black.withValues(alpha:.92),
      builder:(dialogContext)=>Dialog(
        backgroundColor:Colors.black,
        insetPadding:const EdgeInsets.all(12),
        child:SizedBox(
          width:double.infinity,
          height:MediaQuery.of(dialogContext).size.height*.82,
          child:Stack(children:[
            Positioned.fill(
              child:InteractiveViewer(
                minScale:.7,
                maxScale:5,
                child:Image.network(
                  url,
                  fit:BoxFit.contain,
                  loadingBuilder:(context,child,progress)=>progress==null?child:const Center(child:CircularProgressIndicator()),
                  errorBuilder:(context,error,stack)=>const Center(child:Text('Could not load receipt image.',style:TextStyle(color:Colors.white))),
                ),
              ),
            ),
            Positioned(
              top:8,
              right:8,
              child:Material(
                color:Colors.black.withValues(alpha:.7),
                shape:const CircleBorder(),
                child:IconButton(
                  tooltip:'Close receipt',
                  onPressed:()=>Navigator.of(dialogContext).pop(),
                  icon:const Icon(Icons.close_rounded,color:Colors.white),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _review(Map<String,dynamic> order, String decision) async {
    final id = (order['id'] ?? '').toString();
    if (id.isEmpty) return;
    try {
      await CommerceLocalStore.reviewCardPayment(id, decision);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(decision == 'approve' ? 'Payment confirmed and product delivered.' : 'Payment rejected.'),
      ));
      await load();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not review payment: $error')));
    }
  }

  Widget walletBody() => wallets.isEmpty
    ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No user wallets found yet.')))
    : ListView(padding: const EdgeInsets.all(16), children: [
        Text('Live VCoin wallets', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        const Text('Balances are read directly from the server. Every adjustment is recorded in the wallet ledger and admin audit log.'),
        const SizedBox(height: 12),
        for (final wallet in wallets)
          Card(child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text((wallet['username'] ?? 'VOIDCORE user').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              SelectableText(wallet['user_id'].toString(), style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: Text('${CommerceLocalStore.formatCount(wallet['balance'])} VCoins',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900))),
                TextButton.icon(
                  onPressed: () => _adjustWallet(wallet, true),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add'),
                ),
                TextButton.icon(
                  onPressed: () => _adjustWallet(wallet, false),
                  icon: const Icon(Icons.remove_rounded),
                  label: const Text('Deduct'),
                ),
              ]),
            ]),
          )),
      ]);

  Future<void> _adjustWallet(Map<String,dynamic> wallet, bool add) async {
    final amountController = TextEditingController();
    final reasonController = TextEditingController();
    final amount = await showDialog<Map<String,String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(add ? 'Add VCoins' : 'Deduct VCoins'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Account: ${wallet['username'] ?? wallet['user_id']}'),
          const SizedBox(height: 12),
          TextField(
            controller: amountController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'VCoin amount', hintText: 'Enter a positive amount'),
          ),
          TextField(
            controller: reasonController,
            maxLength: 200,
            decoration: const InputDecoration(labelText: 'Reason', hintText: 'Required for the audit log'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, {
            'amount': amountController.text.trim(),
            'reason': reasonController.text.trim(),
          }), child: Text(add ? 'Add VCoins' : 'Deduct VCoins')),
        ],
      ),
    );
    amountController.dispose();
    reasonController.dispose();
    if (amount == null) return;
    final value = int.tryParse(amount['amount'] ?? '');
    final reason = amount['reason'] ?? '';
    if (value == null || value <= 0 || reason.length < 3) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a positive amount and a reason of at least 3 characters.')));
      return;
    }
    try {
      final signedAmount = add ? value : -value;
      final balance = await CommerceLocalStore.adjustVCoins(wallet['user_id'].toString(), signedAmount, reason);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Wallet updated. New balance: ${CommerceLocalStore.formatCount(balance)} VCoins.')));
      await load();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not update wallet: $error')));
    }
  }

  Widget plansBody() => plans.isEmpty
    ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No subscription plans found. Add plans in Store product management.')))
    : ListView(padding: const EdgeInsets.all(16), children: [
        Text('Subscription plan catalog', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        const Text('These plans are loaded from the server product catalog. Edit pricing and availability in Store.'),
        const SizedBox(height: 12),
        for (final plan in plans)
          Card(child: ListTile(
            leading: const Icon(Icons.workspace_premium_rounded),
            title: Text(plan['name'].toString()),
            subtitle: Text('${plan['volume']} · ${(plan['prices'] as Map).entries.map((e) => '${e.key} months: ${money(e.value)}').join(' · ')}'),
            trailing: Icon(plan['enabled'] == true ? Icons.check_circle_rounded : Icons.pause_circle_rounded,
              color: plan['enabled'] == true ? Colors.green : Theme.of(context).colorScheme.onSurfaceVariant),
          )),
      ]);
}

class MyOrdersPage extends StatefulWidget {
  const MyOrdersPage({super.key});
  @override State<MyOrdersPage> createState()=>_MyOrdersPageState();
}
class _MyOrdersPageState extends State<MyOrdersPage> {
  List<Map<String,dynamic>> records=[];
  @override void initState(){super.initState();_load();}
  Future<void> _load() async {final r=await CommerceLocalStore.records(CommerceLocalStore.ordersKey);final user=await VoidcoreAuthService().currentUser();final id=(user?['id']??'guest').toString();if(mounted)setState(()=>records=r.where((e)=>e['ownerId']==id).toList());}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('My Orders'),actions:[IconButton(onPressed:_load,icon:const Icon(Icons.refresh_rounded))]),body:records.isEmpty?const Center(child:Text('No local order drafts yet.')):ListView(padding:const EdgeInsets.all(16),children:[for(final r in records)Card(child:ListTile(leading:const Icon(Icons.receipt_long_rounded),title:Text((r['product']??'Order').toString()),subtitle:Text((r['id']??'').toString()+' · '+(r['status']??'').toString())))]));
}

class RedeemPage extends StatefulWidget {
  const RedeemPage({super.key});
  @override State<RedeemPage> createState()=>_RedeemPageState();
}
class _RedeemPageState extends State<RedeemPage>{
  final controller=TextEditingController();bool busy=false;String? message;
  @override void dispose(){controller.dispose();super.dispose();}
  Future<void> redeem() async {
    final code = controller.text.trim();
    if (code.isEmpty) return;
    setState(() { busy = true; message = null; });
    try {
      final user = await VoidcoreAuthService().currentUser();
      final ownerId = (user?['id'] ?? '').toString();
      if (ownerId.isEmpty) throw Exception('Sign in to redeem a gift card.');
      final result = await CommerceLocalStore.redeemGiftCard(code, ownerId);
      if (!mounted) return;
      if (result == null) throw Exception('Gift card redemption returned no result.');
      setState(() {
        busy = false;
        message = result['rewardType'] == 'coins'
          ? 'Added ${CommerceLocalStore.formatCount(result['amount'])} VCoins. New balance: ${CommerceLocalStore.formatCount(result['balance'])}.'
          : 'Plan ${result['name']} · ${CommerceLocalStore.formatCount(result['volume'])} bytes · ${result['days']} days activated.';
      });
    } catch (error) {
      if (mounted) setState(() { busy = false; message = error.toString().replaceFirst('Exception: ', ''); });
    }
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Redeem Gift Card')),body:ListView(padding:const EdgeInsets.all(20),children:[
    const Icon(Icons.card_giftcard_rounded,size:54),const SizedBox(height:18),
    const Text('Enter your gift card code',textAlign:TextAlign.center,style:TextStyle(fontSize:20,fontWeight:FontWeight.w800)),
    const SizedBox(height:16),TextField(controller:controller,textCapitalization:TextCapitalization.characters,decoration:const InputDecoration(labelText:'Gift card code',border:OutlineInputBorder())),
    const SizedBox(height:12),FilledButton(onPressed:busy?null:redeem,child:busy?const CircularProgressIndicator():const Text('Redeem')),
    if(message!=null)Padding(padding:const EdgeInsets.only(top:14),child:Text(message!,textAlign:TextAlign.center)),
  ]));
}

class AdminCodeManagementPage extends StatefulWidget {
  final String kind;
  const AdminCodeManagementPage({super.key, required this.kind});
  @override
  State<AdminCodeManagementPage> createState() => _AdminCodeManagementPageState();
}

class _AdminCodeManagementPageState extends State<AdminCodeManagementPage> {
  List<Map<String,dynamic>> rows = [];
  bool loading = true;
  String? loadError;
  bool saving = false;

  bool get isGift => widget.kind == 'Gift Cards';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; loadError = null; });
    try {
      final result = isGift
        ? await CommerceLocalStore.adminGiftCards()
        : await CommerceLocalStore.adminPromoCodes();
      if (mounted) setState(() => rows = result);
    } catch (error) {
      if (mounted) setState(() => loadError = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> create() async {
    final code = TextEditingController(
      text: 'VOID-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
    );
    final value = TextEditingController(text: '100');
    final name = TextEditingController(text: 'VOIDCORE Plus');
    final volume = TextEditingController(text: '50 GB');
    final days = TextEditingController(text: '30');
    final limit = TextEditingController(text: isGift ? '1' : '0');
    String reward = 'coins';
    String promoKind = 'percent';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialog) => AlertDialog(
          title: Text('Create ${isGift ? 'Gift Card' : 'Promo Code'}'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: code, textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Code')),
            if (isGift) ...[
              DropdownButtonFormField<String>(
                value: reward,
                decoration: const InputDecoration(labelText: 'Reward type'),
                items: const [
                  DropdownMenuItem(value: 'coins', child: Text('VCoins')),
                  DropdownMenuItem(value: 'subscription', child: Text('Plan')),
                ],
                onChanged: (value) => setDialog(() => reward = value ?? 'coins'),
              ),
              if (reward == 'coins')
                TextField(controller: value, keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'VCoin amount')),
              if (reward == 'subscription') ...[
                TextField(controller: name, decoration: const InputDecoration(labelText: 'Plan name')),
                TextField(controller: volume, decoration: const InputDecoration(labelText: 'Volume (e.g. 50 GB)')),
                TextField(controller: days, keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Duration (days)')),
              ],
            ] else ...[
              DropdownButtonFormField<String>(
                value: promoKind,
                decoration: const InputDecoration(labelText: 'Discount type'),
                items: const [
                  DropdownMenuItem(value: 'percent', child: Text('Percentage')),
                  DropdownMenuItem(value: 'fixed', child: Text('Fixed amount (Toman)')),
                ],
                onChanged: (value) => setDialog(() => promoKind = value ?? 'percent'),
              ),
              TextField(controller: value, keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: promoKind == 'percent' ? 'Discount (%)' : 'Discount (Toman)')),
            ],
            TextField(controller: limit, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Maximum uses (0 = unlimited)')),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Create')),
          ],
        ),
      ),
    );
    if (ok != true) {
      code.dispose(); value.dispose(); name.dispose(); volume.dispose(); days.dispose(); limit.dispose();
      return;
    }
    final normalized = CommerceLocalStore.normalizeCode(code.text);
    final number = int.tryParse(value.text) ?? 0;
    final maxUses = int.tryParse(limit.text) ?? -1;
    final row = isGift
      ? <String,dynamic>{
          'code': normalized, 'rewardType': reward, 'amount': number,
          'name': name.text.trim(), 'volume': volume.text.trim(),
          'volumeBytes': CommerceLocalStore.parseVolume(volume.text),
          'days': int.tryParse(days.text) ?? 0, 'limit': maxUses,
          'enabled': true,
        }
      : <String,dynamic>{
          'code': normalized, 'kind': promoKind, 'value': number,
          'limit': maxUses, 'enabled': true,
        };
    code.dispose(); value.dispose(); name.dispose(); volume.dispose(); days.dispose(); limit.dispose();
    if (normalized.length < 3 || maxUses < 0 || number <= 0 ||
        (isGift && reward == 'subscription' &&
          (row['volumeBytes'] <= 0 || row['days'] <= 0 || row['name'].toString().isEmpty))) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Check the code, reward, value, volume, duration, and usage limit.')),
      );
      return;
    }
    if (mounted) setState(() => saving = true);
    try {
      if (isGift) {
        await CommerceLocalStore.saveGiftCard(row);
      } else {
        await CommerceLocalStore.savePromoCode(row);
      }
      await load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${widget.kind == 'Gift Cards' ? 'Gift card' : 'Promo code'} saved to the server.')),
      );
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not create code: $error')),
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> toggle(Map<String,dynamic> row, bool enabled) async {
    try {
      if (isGift) {
        await CommerceLocalStore.toggleGiftCard(row['code'].toString(), enabled);
      } else {
        await CommerceLocalStore.togglePromoCode(row['code'].toString(), enabled);
      }
      await load();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update code: $error')),
      );
    }
  }

  Future<void> delete(Map<String,dynamic> row) async {
    final code=(row['code']??'').toString();
    if(code.isEmpty)return;
    final confirmed=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        icon:const Icon(Icons.delete_forever_rounded,color:Color(0xFFEF5350)),
        title:Text('Delete ${isGift ? 'gift card' : 'promo code'}?'),
        content:Text('Are you sure you want to permanently delete "$code"? This cannot be undone.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
          FilledButton.icon(
            style:FilledButton.styleFrom(backgroundColor:const Color(0xFFDC4444),foregroundColor:Colors.white),
            onPressed:()=>Navigator.pop(dialogContext,true),
            icon:const Icon(Icons.delete_outline_rounded),
            label:const Text('Delete'),
          ),
        ],
      ),
    )??false;
    if(!confirmed)return;
    try{
      if(isGift){
        await CommerceLocalStore.deleteGiftCard(code);
      }else{
        await CommerceLocalStore.deletePromoCode(code);
      }
      await load();
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('${isGift ? 'Gift card' : 'Promo code'} deleted.')),
      );
    }catch(error){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('Could not delete code: $error')),
      );
    }
  }

  String _rowSubtitle(Map<String,dynamic> row) {
    if (isGift) {
      if (row['rewardType'] == 'coins') {
        return '${CommerceLocalStore.formatCount(row['amount'])} VCoins · ${CommerceLocalStore.formatCount(row['used'])}/${row['limit'] == 0 ? '∞' : CommerceLocalStore.formatCount(row['limit'])} uses';
      }
      return '${row['name']} · ${row['volume']} · ${row['days']} days · ${row['used']}/${row['limit'] == 0 ? '∞' : row['limit']} uses';
    }
    return '${row['kind'] == 'percent' ? '${row['value']}%' : '${row['value']} T'} discount · ${row['used']} used';
  }

  @override
  Widget build(BuildContext context) => Column(children: [
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(children: [
        Expanded(child: Text(widget.kind,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900))),
        IconButton(onPressed: loading ? null : load, tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded)),
        const SizedBox(width: 4),
        FilledButton.icon(onPressed: saving ? null : create,
          icon: const Icon(Icons.add_rounded), label: const Text('Create')),
      ]),
    ),
    Expanded(
      child: loading
        ? const Center(child: CircularProgressIndicator())
        : loadError != null
          ? Center(child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.cloud_off_rounded, size: 38),
                const SizedBox(height: 10),
                Text(loadError!, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton.icon(onPressed: load, icon: const Icon(Icons.refresh_rounded), label: const Text('Try again')),
              ]),
            ))
          : rows.isEmpty
            ? Center(child: Text('No ${widget.kind.toLowerCase()} found. Create the first one.'))
            : ListView(padding: const EdgeInsets.all(12), children: [
                for (final row in rows)
                  Card(child: ListTile(
                    leading: Icon(isGift ? Icons.card_giftcard_rounded : Icons.local_offer_rounded),
                    title: Text(row['code'].toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(_rowSubtitle(row)),
                    trailing: Row(mainAxisSize:MainAxisSize.min,children:[
                      Switch(
                        value: row['enabled'] == true,
                        onChanged: (value) => toggle(row, value),
                      ),
                      IconButton(
                        tooltip:'Delete ${isGift ? 'gift card' : 'promo code'}',
                        onPressed:()=>delete(row),
                        icon:const Icon(Icons.delete_outline_rounded,color:Color(0xFFEF5350)),
                      ),
                    ]),
                  )),
              ]),
    ),
  ]);
}
