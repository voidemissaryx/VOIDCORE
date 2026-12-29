import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../services/monetization_service.dart';
import 'app_motion.dart';
import 'admin_promo_codes_page.dart';

class AdminStorePage extends StatefulWidget {
  const AdminStorePage({super.key});
  @override
  State<AdminStorePage> createState() => _AdminStorePageState();
}

class _AdminStorePageState extends State<AdminStorePage> {
  final _service = MonetizationService();
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _plans = [];
  List<Map<String, dynamic>> _packages = [];
  List<Map<String, dynamic>> _methods = [];
  List<Map<String, dynamic>> _categories = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final values = await Future.wait([
        _service.adminList('subscription_plans', query: 'select=*&order=sort_order.asc'),
        _service.adminList('vcoin_packages', query: 'select=*&order=sort_order.asc'),
        _service.adminList('payment_methods', query: 'select=*&order=sort_order.asc'),
        _service.adminList('store_categories', query: 'select=*&order=sort_order.asc'),
      ]);
      if (!mounted) return;
      setState(() { _plans=values[0]; _packages=values[1]; _methods=values[2]; _categories=values[3]; _loading=false; });
    } catch (e) {
      if (mounted) setState(() { _error=e.toString().replaceFirst('Exception: ', ''); _loading=false; });
    }
  }

  Future<void> _editPlan(Map<String,dynamic> plan) async {
    final vcoin=TextEditingController(text:'${plan['price_vcoin'] ?? 0}');
    final cash=TextEditingController(text:'${plan['price_cash'] ?? 0}');
    final currentQuotaGb=((plan['daily_quota_bytes'] as num?)?.toDouble() ?? 0)/1000000000;
    final quota=TextEditingController(text:'${currentQuotaGb > 0 ? currentQuotaGb : (plan['tier_key']=='pro' ? 150 : 50)}');
    bool allowCoins=plan['allow_vcoin']==true, allowCash=plan['allow_manual_cash']==true, active=plan['is_active']==true;
    String? categoryId=plan['category_id']?.toString();
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialog)=>AlertDialog(
      title:Text((plan['name']??'Subscription').toString()),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:vcoin,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Price (VCoin)')),
        TextField(controller:cash,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Price (cash)')),
        TextField(controller:quota,enabled:!unlimited,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Daily quota (GB)')),
        DropdownButtonFormField<String>(value:categoryId??'',decoration:const InputDecoration(labelText:'Category'),items:[const DropdownMenuItem(value:'',child:Text('Uncategorized')),..._categories.map((cat)=>DropdownMenuItem(value:cat['id'].toString(),child:Text(cat['name'].toString())))],onChanged:(v)=>setDialog(()=>categoryId=v),),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Allow VCoin'),value:allowCoins,onChanged:(v)=>setDialog(()=>allowCoins=v)),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Allow manual cash'),value:allowCash,onChanged:(v)=>setDialog(()=>allowCash=v)),
        
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Active in Store'),value:active,onChanged:(v)=>setDialog(()=>active=v)),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Save'))],
    )));
    if(ok!=true)return;
    final vc=int.tryParse(vcoin.text.trim()), ca=double.tryParse(cash.text.trim()), quotaGb=double.tryParse(quota.text.trim());
    if(vc==null||vc<0||ca==null||ca<0||quotaGb==null||quotaGb<=0){_message('Enter valid prices and a positive daily quota.');return;}
    await _run(()=>_service.adminUpdate('subscription_plans',plan['id'].toString(),{
      'price_vcoin':vc,'price_cash':ca,'allow_vcoin':allowCoins,'allow_manual_cash':allowCash,'is_active':active,'daily_quota_bytes':(quotaGb*1000000000).round(),'category_id':categoryId==null||categoryId!.isEmpty?null:categoryId,
    }));
  }

  Future<void> _addPackage() async {
    final name=TextEditingController(),base=TextEditingController(),bonus=TextEditingController(text:'0'),cash=TextEditingController();
    String? categoryId;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialog)=>AlertDialog(
      title:const Text('New VCoin package'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:name,decoration:const InputDecoration(labelText:'Package name')),
        TextField(controller:base,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Base VCoins')),
        TextField(controller:bonus,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Bonus VCoins')),
        TextField(controller:cash,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Cash price')),
        DropdownButtonFormField<String>(value:categoryId??'',decoration:const InputDecoration(labelText:'Category'),items:[const DropdownMenuItem(value:'',child:Text('Uncategorized')),..._categories.map((cat)=>DropdownMenuItem(value:cat['id'].toString(),child:Text(cat['name'].toString())))],onChanged:(v)=>setDialog(()=>categoryId=v),),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Create'))],
    )));
    if(ok!=true)return;
    final b=int.tryParse(base.text.trim()),bo=int.tryParse(bonus.text.trim()),p=double.tryParse(cash.text.trim());
    if(name.text.trim().isEmpty||b==null||b<=0||bo==null||bo<0||p==null||p<=0){_message('Enter valid package details.');return;}
    await _run(()=>_service.adminInsert('vcoin_packages',{'name':name.text.trim(),'base_vcoins':b,'bonus_vcoins':bo,'price_cash':p,'is_active':true,'category_id':categoryId==null||categoryId!.isEmpty?null:categoryId}));
  }

  Future<void> _editPackage(Map<String,dynamic> pack) async {
    final name=TextEditingController(text:'${pack['name']??''}');
    final base=TextEditingController(text:'${pack['base_vcoins']??0}');
    final bonus=TextEditingController(text:'${pack['bonus_vcoins']??0}');
    final cash=TextEditingController(text:'${pack['price_cash']??0}');
    String? categoryId=pack['category_id']?.toString();
    bool active=pack['is_active']==true;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialog)=>AlertDialog(
      title:const Text('Edit VCoin package'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:name,decoration:const InputDecoration(labelText:'Package name')),
        TextField(controller:base,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Base VCoins')),
        TextField(controller:bonus,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Bonus VCoins')),
        TextField(controller:cash,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Cash price')),
        DropdownButtonFormField<String>(value:categoryId??'',decoration:const InputDecoration(labelText:'Category'),items:[const DropdownMenuItem(value:'',child:Text('Uncategorized')),..._categories.map((cat)=>DropdownMenuItem(value:cat['id'].toString(),child:Text(cat['name'].toString())))],onChanged:(v)=>setDialog(()=>categoryId=v)),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Active in Store'),value:active,onChanged:(v)=>setDialog(()=>active=v)),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Save'))],
    )));
    if(ok!=true)return;
    final b=int.tryParse(base.text.trim()),bo=int.tryParse(bonus.text.trim()),p=double.tryParse(cash.text.trim());
    if(name.text.trim().isEmpty||b==null||b<=0||bo==null||bo<0||p==null||p<=0){_message('Enter valid package details.');return;}
    await _run(()=>_service.adminUpdate('vcoin_packages',pack['id'].toString(),{
      'name':name.text.trim(),'base_vcoins':b,'bonus_vcoins':bo,'price_cash':p,
      'category_id':categoryId==null||categoryId!.isEmpty?null:categoryId,'is_active':active,
    }));
  }

  Future<void> _addPaymentMethod() async {
    final name=TextEditingController(),bank=TextEditingController(),number=TextEditingController(),holder=TextEditingController(),color=TextEditingController(text:'#34265C'),instructions=TextEditingController();
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('New payment method'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:name,decoration:const InputDecoration(labelText:'Display name')),
        TextField(controller:bank,decoration:const InputDecoration(labelText:'Bank name')),
        TextField(controller:number,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Card number')),
        TextField(controller:holder,decoration:const InputDecoration(labelText:'Cardholder name')),
        TextField(controller:color,decoration:const InputDecoration(labelText:'Card color (HEX)')),
        TextField(controller:instructions,decoration:const InputDecoration(labelText:'Payment instructions')),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Create'))],
    ));
    if(ok!=true)return;
    if(name.text.trim().isEmpty||number.text.trim().isEmpty||holder.text.trim().isEmpty||!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(color.text.trim())){_message('Complete the card details and enter a valid HEX color.');return;}
    await _run(()=>_service.adminInsert('payment_methods',{'display_name':name.text.trim(),'bank_name':bank.text.trim(),'card_number':number.text.trim(),'cardholder_name':holder.text.trim(),'card_color':color.text.trim(),'instructions':instructions.text.trim(),'is_active':true}));
  }

  Future<void> _addCategory() async {
    final name=TextEditingController();
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('New category'),content:TextField(controller:name,decoration:const InputDecoration(labelText:'Category name')),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Create'))],
    ));
    if(ok!=true||name.text.trim().isEmpty)return;
    final slug=name.text.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'),'-').replaceAll(RegExp(r'^-|-$'),'');
    if(slug.isEmpty){_message('Use a category name containing English letters or numbers.');return;}
    await _run(()=>_service.adminInsert('store_categories',{'name':name.text.trim(),'slug':slug,'is_active':true}));
  }

  Future<void> _run(Future<void> Function() action) async {
    try { await action(); if(mounted){_message('Saved successfully.'); await _load();} }
    catch(e){_message(e.toString().replaceFirst('Exception: ',''));}
  }
  void _message(String value){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(value)));}

  @override
  Widget build(BuildContext context) {
    if(_loading)return const Center(child:CircularProgressIndicator());
    if(_error!=null)return Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[Text(_error!,textAlign:TextAlign.center),const SizedBox(height:12),FilledButton(onPressed:_load,child:const Text('Retry'))])));
    return RefreshIndicator(onRefresh:_load,child:ListView(padding:const EdgeInsets.all(16),children:_staggeredChildren([
      Card(child:ListTile(
        leading:const Icon(Symbols.local_offer_rounded),
        title:const Text('Promo codes',style:TextStyle(fontWeight:FontWeight.w800)),
        subtitle:const Text('Create discounts for all products or selected plans and VCoin packages.'),
        trailing:const Icon(Symbols.chevron_right_rounded),
        onTap:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>const Scaffold(appBar:AppBar(title:Text('Promo codes')),body:AdminPromoCodesPage()))),
      )),
      _header('Subscription plans',Symbols.workspace_premium_rounded),
      for(final p in _plans) Card(child:ListTile(
        leading:Icon(p['tier_key']=='pro'?Symbols.workspace_premium_rounded:Symbols.shield_rounded),
        title:Text((p['name']??'Plan').toString()),
        subtitle:Text('${p['duration_days']} days · ${p['daily_quota_bytes']} bytes/day · ${p['is_active']==true?'Active':'Disabled'}'),
        trailing:IconButton(icon:const Icon(Symbols.edit_rounded),onPressed:()=>_editPlan(p)),
      )),
      const SizedBox(height:16),
      _header('VCoin packages',Symbols.toll_rounded,action:IconButton(onPressed:_addPackage,icon:const Icon(Symbols.add_rounded))),
      for(final p in _packages) Card(child:ListTile(
        leading:const Icon(Symbols.card_giftcard_rounded),
        title:Text((p['name']??'Package').toString()),
        subtitle:Text('${p['base_vcoins']} + ${p['bonus_vcoins']} bonus · ${p['price_cash']}'),
        trailing:Row(mainAxisSize:MainAxisSize.min,children:[IconButton(icon:const Icon(Symbols.edit_rounded),onPressed:()=>_editPackage(p)),IconButton(icon:const Icon(Symbols.delete_outline_rounded),onPressed:()=>_confirmDelete('vcoin_packages',p['id'].toString()))]),
      )),
      const SizedBox(height:16),
      _header('Payment methods',Symbols.credit_card_rounded,action:IconButton(onPressed:_addPaymentMethod,icon:const Icon(Symbols.add_rounded))),
      for(final p in _methods) Card(child:ListTile(
        leading:CircleAvatar(backgroundColor:_color(p['card_color']?.toString()),child:const Icon(Symbols.credit_card_rounded,color:Colors.white)),
        title:Text((p['display_name']??'Card').toString()),
        subtitle:Text('${p['card_number']} · ${p['cardholder_name']} · ${p['is_active']==true?'Active':'Disabled'}'),
        trailing:Row(mainAxisSize:MainAxisSize.min,children:[IconButton(icon:Icon(p['is_active']==true?Symbols.visibility_off_rounded:Symbols.visibility_rounded),onPressed:()=>_run(()=>_service.adminUpdate('payment_methods',p['id'].toString(),{'is_active':p['is_active']!=true}))),IconButton(icon:const Icon(Symbols.delete_outline_rounded),onPressed:()=>_confirmDelete('payment_methods',p['id'].toString()))]),
      )),
      const SizedBox(height:16),
      _header('Categories',Symbols.category_rounded,action:IconButton(onPressed:_addCategory,icon:const Icon(Symbols.add_rounded))),
      for(final p in _categories) Card(child:ListTile(
        title:Text((p['name']??'Category').toString()),
        subtitle:Text((p['slug']??'').toString()),
        trailing:IconButton(icon:const Icon(Symbols.delete_outline_rounded),onPressed:()=>_confirmDelete('store_categories',p['id'].toString())),
      )),
    ])));
  }

  List<Widget> _staggeredChildren(List<Widget> children)=>[
    for(var index=0;index<children.length;index++)
      AppStaggeredEntrance(key:ValueKey('admin-store-$index'),index:index,child:children[index]),
  ];

  Future<void> _confirmDelete(String table,String id) async {
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Delete item?'),content:const Text('This item will be removed from the catalog.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Delete'))],
    ));
    if(yes==true)await _run(()=>_service.adminDelete(table,id));
  }

  Color _color(String? value){final s=(value??'').replaceFirst('#','');final n=int.tryParse(s,radix:16);return n==null?const Color(0xff34265c):Color(0xff000000|n);}
  Widget _header(String title,IconData icon,{Widget? action})=>Padding(padding:const EdgeInsets.only(bottom:8),child:Row(children:[Icon(icon,color:Theme.of(context).colorScheme.primary),const SizedBox(width:8),Expanded(child:Text(title,style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800))),if(action!=null)action]));
}
