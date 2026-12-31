import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  static List<Map<String,dynamic>> seed() => [
    {'id':'c200','type':'coin','name':'200 VCoins','amount':200,'bonus':0,'price':0,'enabled':true},
    {'id':'c500','type':'coin','name':'500 VCoins','amount':500,'bonus':0,'price':0,'enabled':true},
    {'id':'c1000','type':'coin','name':'1,000 VCoins','amount':1000,'bonus':100,'price':0,'enabled':true},
    {'id':'c2500','type':'coin','name':'2,500 VCoins','amount':2500,'bonus':250,'price':0,'enabled':true},
    {'id':'plus','type':'sub','name':'VOIDCORE Plus','volume':'50 GB','prices':{'1':0,'3':0,'6':0,'12':0},'enabled':true},
    {'id':'pro','type':'sub','name':'VOIDCORE Pro','volume':'150 GB','prices':{'1':0,'3':0,'6':0,'12':0},'enabled':true},
  ];
  static Future<List<Map<String,dynamic>>> products() async {
    final p=await SharedPreferences.getInstance(); final raw=p.getString(productsKey);
    if(raw==null){final v=seed();await p.setString(productsKey,jsonEncode(v));return v;}
    try{return (jsonDecode(raw) as List).map((e)=>Map<String,dynamic>.from(e)).toList();}catch(_){return seed();}
  }
  static Future<void> save(List<Map<String,dynamic>> v) async {final p=await SharedPreferences.getInstance();await p.setString(productsKey,jsonEncode(v));}
  static Future<List<Map<String,dynamic>>> records(String key) async {final p=await SharedPreferences.getInstance();try{return (jsonDecode(p.getString(key)??'[]') as List).map((e)=>Map<String,dynamic>.from(e)).toList();}catch(_){return [];}}
  static Future<void> saveRecords(String key,List<Map<String,dynamic>> rows) async {final p=await SharedPreferences.getInstance();await p.setString(key,jsonEncode(rows));}
  static String normalizeCode(String value)=>value.trim().toUpperCase().replaceAll(' ','');
  static String formatCount(dynamic value){
    final number=(value as num?)?.toInt()??0;
    return number.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'),(_)=>',');
  }
  static Future<int> walletBalance(String ownerId) async {
    final wallets=await records(walletBalancesKey);
    final index=wallets.indexWhere((e)=>e['ownerId']==ownerId);
    return index<0?0:(wallets[index]['balance'] as num?)?.toInt()??0;
  }
  static Future<Map<String,dynamic>?> redeemGiftCard(String code,String ownerId) async {
    final cards=await records(giftCardsKey);final redeemed=await records(redeemedKey);final normalized=normalizeCode(code);
    final index=cards.indexWhere((e)=>normalizeCode((e['code']??'').toString())==normalized&&e['enabled']!=false);
    if(index<0)return {'error':'کد هدیه معتبر نیست یا غیرفعال شده است'};
    final card=cards[index];final used=(card['used'] as num?)?.toInt()??0;final limit=(card['limit'] as num?)?.toInt()??1;
    if(used>=limit)return {'error':'ظرفیت استفاده از این کد تمام شده است'};
    if(redeemed.any((e)=>e['code']==normalized&&e['ownerId']==ownerId))return {'error':'این کد قبلاً توسط این حساب استفاده شده است'};
    cards[index]={...card,'used':used+1};redeemed.insert(0,{'code':normalized,'ownerId':ownerId,'at':DateTime.now().toIso8601String()});
    if(card['rewardType']=='coins'){
      final wallets=await records(walletBalancesKey);final i=wallets.indexWhere((e)=>e['ownerId']==ownerId);
      if(i<0){wallets.add({'ownerId':ownerId,'balance':(card['amount'] as num?)?.toInt()??0});}
      else{wallets[i]={...wallets[i],'balance':((wallets[i]['balance'] as num?)?.toInt()??0)+((card['amount'] as num?)?.toInt()??0)};}
      await saveRecords(walletBalancesKey,wallets);
    }else{
      final entitlements=await records(entitlementsKey);final days=(card['days'] as num?)?.toInt()??30;
      final now=DateTime.now();final i=entitlements.indexWhere((e)=>e['ownerId']==ownerId);
      final entitlement={'ownerId':ownerId,'name':card['name'],'volume':card['volume'],'days':days,'activatedAt':now.toIso8601String(),'expiresAt':now.add(Duration(days:days)).toIso8601String()};
      if(i<0){entitlements.add(entitlement);}else{entitlements[i]=entitlement;}
      await saveRecords(entitlementsKey,entitlements);
    }
    await saveRecords(giftCardsKey,cards);await saveRecords(redeemedKey,redeemed);return card;
  }
  static Future<Map<String,dynamic>?> findPromo(String code) async {
    final promos=await records(promoCodesKey);final normalized=normalizeCode(code);
    for(final promo in promos){if(normalizeCode((promo['code']??'').toString())==normalized&&promo['enabled']!=false){final expiry=DateTime.tryParse((promo['expiresAt']??'').toString());if(expiry!=null&&expiry.isBefore(DateTime.now()))return null;final used=(promo['used'] as num?)?.toInt()??0;final limit=(promo['limit'] as num?)?.toInt()??0;if(limit>0&&used>=limit)return null;return promo;}}
    return null;
  }
  static Future<void> addOrder(Map<String,dynamic> item,int months,String ownerId,{int discount=0,String? promoCode}) async {
    final p=await SharedPreferences.getInstance(); final list=await records(ordersKey);
    final prices=item['prices'] as Map?; final price=months==0?(item['price']??0):(prices?[months.toString()]??0);
    list.insert(0,{'id':'VC-'+DateTime.now().millisecondsSinceEpoch.toString(),'product':item['name'],'ownerId':ownerId,'originalPrice':price,'price':((price as num).toInt()-discount).clamp(0,(price as num).toInt()),'discount':discount,'promoCode':promoCode,'status':'Local draft','createdAt':DateTime.now().toIso8601String()});
    await p.setString(ordersKey,jsonEncode(list));
    if(promoCode!=null){final promos=await records(promoCodesKey);final i=promos.indexWhere((e)=>normalizeCode((e['code']??'').toString())==normalizeCode(promoCode));if(i>=0){final v=Map<String,dynamic>.from(promos[i]);v['used']=((v['used'] as num?)?.toInt()??0)+1;promos[i]=v;await saveRecords(promoCodesKey,promos);}}
    if(item['type']=='coin'){final pay=await records(paymentsKey);pay.insert(0,{'id':list.first['id'],'product':item['name'],'ownerId':ownerId,'price':price,'status':'Payment setup required','createdAt':DateTime.now().toIso8601String()});await p.setString(paymentsKey,jsonEncode(pay));}
  }
}

class StorePage extends StatefulWidget {
  final String initialCategory;
  const StorePage({super.key,this.initialCategory='Coins'});
  @override State<StorePage> createState()=>_StorePageState();
}
class _StorePageState extends State<StorePage> {
  List<Map<String,dynamic>> items=[]; bool loading=true; String category='Coins'; String period='1';
  @override void initState(){super.initState();category=widget.initialCategory;load();}
  Future<void> load() async {final v=await CommerceLocalStore.products();if(mounted)setState(() { items=v; loading=false; });}
  String money(dynamic value){final n=(value as num?)?.toInt()??0;if(n<=0)return 'قیمت تعیین نشده';return n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'),(_)=>',')+' T';}
  Future<void> choose(Map<String,dynamic> item) async {
    final prices=item['prices'] as Map?;final cost=item['type']=='coin'?item['price']:(prices?[period]??0);
    if((cost as num? ?? 0)<=0){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('قیمت این محصول هنوز تنظیم نشده است')));return;}
    final promoController=TextEditingController();
    int discount=0;String? promoCode;
    final checkout=await showDialog<bool>(context:context,builder:(dialogContext)=>StatefulBuilder(builder:(dialogContext,setDialogState)=>AlertDialog(
      title:const Text('Checkout'),
      content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(item['name'].toString(),style:const TextStyle(fontWeight:FontWeight.w800)),
        const SizedBox(height:8),Text('Price: ${money(cost)}'),
        const SizedBox(height:12),TextField(controller:promoController,textCapitalization:TextCapitalization.characters,decoration:const InputDecoration(labelText:'Promo code',prefixIcon:Icon(Icons.local_offer_outlined))),
        if(promoCode!=null)Padding(padding:const EdgeInsets.only(top:8),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Discount applied: ${money(discount)}',style:TextStyle(color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.w700)),Text('Final price: ${money(((cost as num).toInt()-discount).clamp(0,(cost as num).toInt()))}',style:const TextStyle(fontWeight:FontWeight.w800))])),
        TextButton(onPressed:()async{final promo=await CommerceLocalStore.findPromo(promoController.text);if(promo==null){setDialogState((){promoCode=null;discount=0;});ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Promo code is invalid or expired')));return;}final raw=(promo['value'] as num?)?.toInt()??0;final computed=promo['kind']=='percent'?(((cost as num).toDouble()*raw)/100).round():raw;setDialogState((){promoCode=CommerceLocalStore.normalizeCode(promoController.text);discount=computed.clamp(0,(cost as num).toInt());});},child:const Text('Apply promo code')),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Continue'))],
    )));
    promoController.dispose();if(checkout!=true)return;
    final user=await VoidcoreAuthService().currentUser();
    final ownerId=(user?['id']??'guest').toString();
    await CommerceLocalStore.addOrder(item,item['type']=='coin'?0:int.parse(period),ownerId,discount:discount,promoCode:promoCode);
    if(!mounted)return;showDialog(context:context,builder:(c)=>AlertDialog(title:const Text('Local order draft'),content:const Text('این سفارش فقط روی همین دستگاه ذخیره شد. پرداخت واقعی، تأیید رسید و شارژ VCoin به سرویس سرور نیاز دارد.'),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('باشه'))]));
  }
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);final scheme=theme.colorScheme;
    final shown=items.where((e)=>e['enabled']!=false&&(category=='All'||(category=='Coins'?e['type']=='coin':(e['type']=='sub'||e['type']=='subscription')))).toList();
    return Scaffold(appBar:AppBar(title:const Text('VOIDCORE Store'),actions:[IconButton(onPressed:load,icon:const Icon(Icons.refresh_rounded))]),
      body:loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(16),children:[
        Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),gradient:const LinearGradient(colors:[Color(0xFF211637),Color(0xFF39205F)])),child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('VOIDCORE STORE',style:TextStyle(color:Colors.white70,fontWeight:FontWeight.w800,letterSpacing:1.4)),SizedBox(height:8),Text('Upgrade your experience',style:TextStyle(color:Colors.white,fontSize:23,fontWeight:FontWeight.w900)),Text('VCoin packages and subscriptions',style:TextStyle(color:Colors.white70))])),
        const SizedBox(height:18),
        SegmentedButton<String>(segments:const [ButtonSegment(value:'All',label:Text('All'),icon:Icon(Icons.apps_rounded)),ButtonSegment(value:'Coins',label:Text('Coins'),icon:Icon(Icons.toll_rounded)),ButtonSegment(value:'Subscription',label:Text('Subscription'),icon:Icon(Icons.workspace_premium_rounded))],selected:{category},onSelectionChanged:(v)=>setState(()=>category=v.first)),
        if(category=='Subscription')... [const SizedBox(height:14),Text('Billing period',style:theme.textTheme.titleSmall),const SizedBox(height:8),Wrap(spacing:7,children:[for(final p in const [('1','Monthly'),('3','3 Months'),('6','6 Months'),('12','Yearly')])ChoiceChip(label:Text(p.$2),selected:period==p.$1,onSelected:(_)=>setState(()=>period=p.$1))])],
        if(category=='Subscriptions')... [const SizedBox(height:12),Card(child:ListTile(leading:const Icon(Icons.shield_rounded),title:const Text('Free'),subtitle:const Text('500 MB · Free plan is not sold in Store'),trailing:const Text('FREE',style:TextStyle(color:Colors.green,fontWeight:FontWeight.w900))))],
        for(final item in shown)...[
          const SizedBox(height:10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children:[
                Container(
                  width:48,height:48,
                  decoration:BoxDecoration(
                    color:scheme.primary.withValues(alpha:.13),
                    borderRadius:BorderRadius.circular(14),
                  ),
                  child:Icon(
                    item['type']=='coin'?Icons.toll_rounded:Icons.workspace_premium_rounded,
                    color:scheme.primary,size:27,
                  ),
                ),
                const SizedBox(width:12),
                Expanded(child:Column(
                  crossAxisAlignment:CrossAxisAlignment.start,
                  children:[
                    Text(item['name'].toString(),style:theme.textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w900)),
                    Text(
                      item['type']=='coin'
                        ? CommerceLocalStore.formatCount(item['amount'])+' VCoins'+((item['bonus']??0)>0?' + '+CommerceLocalStore.formatCount(item['bonus'])+' bonus':'')
                        : item['volume'].toString()+' · '+periodLabel(),
                      style:theme.textTheme.bodySmall?.copyWith(color:scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height:5),
                    Text(
                      money(item['type']=='coin'?item['price']:((item['prices'] as Map?)?[period]??0)),
                      style:TextStyle(color:scheme.primary,fontWeight:FontWeight.w900),
                    ),
                  ],
                )),
                FilledButton(onPressed:()=>choose(item),child:const Text('Select')),
              ]),
            ),
          ),
        ],
        if(shown.isEmpty)const Padding(padding:EdgeInsets.all(24),child:Text('No products available.',textAlign:TextAlign.center)),
        const SizedBox(height:16),const _CommerceNotice(),
      ]));
  }
  String periodLabel()=>switch(period){'1'=>'Monthly','3'=>'3 Months','6'=>'6 Months',_=>'Yearly'};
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
  @override Widget build(BuildContext context){return Column(children:[Padding(padding:const EdgeInsets.fromLTRB(16,12,16,8),child:Row(children:[Expanded(child:Text(widget.section,style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900))),IconButton(onPressed:load,icon:const Icon(Icons.refresh_rounded))])),Expanded(child:loading?const Center(child:CircularProgressIndicator()):switch(widget.section){'Store'=>storeBody(),'Orders'=>recordsBody(orders),'Payments'=>recordsBody(payments),'VCoin Management'=>walletBody(),'Subscriptions'=>subscriptionsBody(),_=>storeBody()})]);}
  Widget storeBody()=>ListView(padding:const EdgeInsets.all(16),children:[Text('Product management',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900)),const Text('ویرایش قیمت، نام، حجم و وضعیت محصولات. تغییرات فقط روی همین دستگاه ذخیره می‌شوند.'),const SizedBox(height:12),for(final item in items)Card(child:ListTile(leading:Icon(item['type']=='coin'?Icons.toll_rounded:Icons.workspace_premium_rounded),title:Text(item['name'].toString()),subtitle:Text(item['type']=='coin'?(CommerceLocalStore.formatCount(item['amount'])+' VCoins · '+money(item['price'])):(item['volume'].toString()+' · '+(item['prices'] as Map).entries.map((e)=>e.key+'M '+money(e.value)).join(' / '))),trailing:PopupMenuButton<String>(onSelected:(v)=>v=='edit'?edit(item):toggle(item),itemBuilder:(_)=>const [PopupMenuItem(value:'edit',child:Text('Edit')),PopupMenuItem(value:'toggle',child:Text('Enable / disable'))]))),const _CommerceNotice()]);
  Future<void> toggle(Map<String,dynamic> item)async{final next=items.map((e)=>e['id']==item['id']?({...e,'enabled':e['enabled']!=true}):e).toList();await CommerceLocalStore.save(next);if(mounted)setState(()=>items=next);}
  Future<void> edit(Map<String,dynamic> item)async{
    final name=TextEditingController(text:item['name'].toString());final amount=TextEditingController(text:(item['amount']??'').toString());final volume=TextEditingController(text:(item['volume']??'').toString());final price=TextEditingController(text:(item['price']??0).toString());final bonus=TextEditingController(text:(item['bonus']??0).toString());final prices=Map<String,dynamic>.from(item['prices'] as Map? ?? {});final coin=item['type']=='coin';
    final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text('Edit '+item['name'].toString()),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:name,decoration:const InputDecoration(labelText:'Name')),if(coin)...[TextField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'VCoin amount')),TextField(controller:bonus,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Bonus VCoins')),TextField(controller:price,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Price (Toman)'))]else... [TextField(controller:volume,decoration:const InputDecoration(labelText:'Volume')),for(final p in const [('1','Monthly'),('3','3 Months'),('6','6 Months'),('12','Yearly')])TextField(key:ValueKey(p.$1),controller:TextEditingController(text:(prices[p.$1]??0).toString()),keyboardType:TextInputType.number,decoration:InputDecoration(labelText:p.$2+' price (Toman)'),onChanged:(v)=>prices[p.$1]=int.tryParse(v)??0)] ])),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Save'))]));
    if(ok!=true)return;final next=items.map((e){if(e['id']!=item['id'])return e;final v=Map<String,dynamic>.from(e)..['name']=name.text.trim();if(coin){v['amount']=int.tryParse(amount.text)??e['amount'];v['bonus']=int.tryParse(bonus.text)??0;v['price']=int.tryParse(price.text)??0;}else{v['volume']=volume.text.trim();v['prices']=prices;}return v;}).toList();await CommerceLocalStore.save(next);if(mounted)setState(()=>items=next);
  }
  Widget recordsBody(List<Map<String,dynamic>> records)=>records.isEmpty?const Center(child:Padding(padding:EdgeInsets.all(24),child:Text('No local records yet.'))):ListView(padding:const EdgeInsets.all(16),children:[for(final r in records)Card(child:ListTile(leading:const Icon(Icons.receipt_long_rounded),title:Text((r['product']??r['id']).toString()),subtitle:Text(r['id'].toString()+' · '+money(r['price'])+' · '+r['status'].toString()))) ,const _CommerceNotice()]);
  Widget walletBody()=>ListView(padding:const EdgeInsets.all(18),children:const [ListTile(leading:Icon(Icons.toll_rounded),title:Text('VCoin wallet'),subtitle:Text('موجودی واقعی به کیف پول سرور متصل نیست. شارژ یا کسر سکه از این صفحه انجام نمی‌شود.')), _CommerceNotice()]);
  Widget subscriptionsBody()=>ListView(padding:const EdgeInsets.all(18),children:const [ListTile(leading:Icon(Icons.shield_rounded),title:Text('Free'),subtitle:Text('500 MB · not sold')),ListTile(leading:Icon(Icons.workspace_premium_rounded),title:Text('Plus'),subtitle:Text('50 GB · Monthly / 3 / 6 / 12 months')),ListTile(leading:Icon(Icons.workspace_premium_rounded),title:Text('Pro'),subtitle:Text('150 GB · Monthly / 3 / 6 / 12 months')),_CommerceNotice()]);
}

class _CommerceNotice extends StatelessWidget{const _CommerceNotice();@override Widget build(BuildContext context)=>Container(margin:const EdgeInsets.only(top:12),padding:const EdgeInsets.all(13),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha:.5),borderRadius:BorderRadius.circular(13)),child:const Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(Icons.info_outline_rounded,size:19),SizedBox(width:9),Expanded(child:Text('Android-only local preview. Data is saved on this device only. Real payments, admin approval, shared wallet balances and VPN subscription enforcement require a secure server connection.'))]));}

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
    if(!mounted)return;setState(() { busy=false; message=result?['error']?.toString()??(result?['rewardType']=='coins'?'${CommerceLocalStore.formatCount(result?['amount'])} VCoins به کیف پول محلی اضافه شد':'اشتراک ${result?['name']} · ${result?['volume']} · ${result?['days']} روز فعال شد'); }); 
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
          DropdownButtonFormField<String>(value:reward,decoration:const InputDecoration(labelText:'Reward type'),items:const [DropdownMenuItem(value:'coins',child:Text('VCoins')),DropdownMenuItem(value:'subscription',child:Text('Subscription'))],onChanged:(v)=>setDialog(()=>reward=v??'coins')),
          if(reward=='coins')TextField(controller:value,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'VCoin amount')),
          if(reward=='subscription')...[
            TextField(controller:name,decoration:const InputDecoration(labelText:'Subscription name')),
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
