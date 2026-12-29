import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../services/monetization_service.dart';

class AdminPromoCodesPage extends StatefulWidget {
  const AdminPromoCodesPage({super.key});
  @override
  State<AdminPromoCodesPage> createState() => _AdminPromoCodesPageState();
}

class _AdminPromoCodesPageState extends State<AdminPromoCodesPage> {
  final _service = MonetizationService();
  bool _loading = true;
  String? _error;
  List<Map<String,dynamic>> _codes = [];
  List<Map<String,dynamic>> _plans = [];
  List<Map<String,dynamic>> _packages = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (mounted) setState(() { _loading=true; _error=null; });
    try {
      final values = await Future.wait([
        _service.adminList('promo_codes', query:'select=*&order=created_at.desc'),
        _service.adminList('subscription_plans', query:'select=id,name&order=sort_order.asc'),
        _service.adminList('vcoin_packages', query:'select=id,name&order=sort_order.asc'),
      ]);
      if (!mounted) return;
      setState(() { _codes=values[0]; _plans=values[1]; _packages=values[2]; _loading=false; });
    } catch(e) {
      if(mounted) setState(() { _error=e.toString().replaceFirst('Exception: ',''); _loading=false; });
    }
  }

  String _targetName(Map<String,dynamic> code) {
    final id=code['target_item_id']?.toString();
    if(id==null) return 'All products';
    for(final item in [..._plans,..._packages]) {
      if(item['id']?.toString()==id) return (item['name']??'Selected product').toString();
    }
    return 'Selected product';
  }

  Future<void> _create() async {
    final code=TextEditingController();
    final description=TextEditingController();
    final value=TextEditingController(text:'10');
    final maxUses=TextEditingController();
    final perUser=TextEditingController(text:'1');
    String discountType='percent', currency='cash', applies='all', payment='both';
    String? targetId;
    bool active=true;
    DateTime? starts, expires;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialog)=>AlertDialog(
      title:const Text('Create promo code'),
      content:SizedBox(width:440,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:code,textCapitalization:TextCapitalization.characters,decoration:const InputDecoration(labelText:'Promo code',hintText:'WELCOME20')),
        TextField(controller:description,decoration:const InputDecoration(labelText:'Description (optional)')),
        DropdownButtonFormField<String>(value:discountType,decoration:const InputDecoration(labelText:'Discount type'),items:const [
          DropdownMenuItem(value:'percent',child:Text('Percentage')),
          DropdownMenuItem(value:'fixed',child:Text('Fixed amount')),
        ],onChanged:(v)=>setDialog(() { discountType=v??'percent'; if(discountType=='fixed'){payment=currency;} })),
        TextField(controller:value,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:discountType=='percent'?'Discount percent':'Discount amount')),
        if(discountType=='fixed') DropdownButtonFormField<String>(value:currency,decoration:const InputDecoration(labelText:'Fixed discount currency'),items:const [
          DropdownMenuItem(value:'cash',child:Text('Cash')),
          DropdownMenuItem(value:'vcoin',child:Text('VCoin')),
        ],onChanged:(v)=>setDialog(() { currency=v??'cash'; payment=currency; })),
        DropdownButtonFormField<String>(value:applies,decoration:const InputDecoration(labelText:'Applies to'),items:const [
          DropdownMenuItem(value:'all',child:Text('All products')),
          DropdownMenuItem(value:'subscription',child:Text('All subscriptions')),
          DropdownMenuItem(value:'vcoin_package',child:Text('All VCoin packages')),
          DropdownMenuItem(value:'specific_item',child:Text('One specific product')),
        ],onChanged:(v)=>setDialog(() { applies=v??'all'; targetId=null; })),
        if(applies=='specific_item') DropdownButtonFormField<String>(
          value:targetId,decoration:const InputDecoration(labelText:'Choose product'),
          items:[..._plans.map((p)=>DropdownMenuItem(value:p['id'].toString(),child:Text(p['name'].toString()))),..._packages.map((p)=>DropdownMenuItem(value:p['id'].toString(),child:Text(p['name'].toString())))],
          onChanged:(v)=>setDialog(() { targetId=v; }),
        ),
        DropdownButtonFormField<String>(value:payment,decoration:const InputDecoration(labelText:'Payment method'),items:const [
          DropdownMenuItem(value:'both',child:Text('Cash and VCoin')),
          DropdownMenuItem(value:'cash',child:Text('Cash only')),
          DropdownMenuItem(value:'vcoin',child:Text('VCoin only')),
        ],onChanged:(v)=>setDialog(() { payment=v??'both'; })),
        TextField(controller:maxUses,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Maximum total uses (blank = unlimited)')),
        TextField(controller:perUser,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Maximum uses per user')),
        ListTile(contentPadding:EdgeInsets.zero,title:Text(starts==null?'Start date: immediately':'Starts: ${starts!.toLocal()}'),trailing:const Icon(Symbols.calendar_month_rounded),onTap:()async{final d=await showDatePicker(context:ctx,firstDate:DateTime.now().subtract(const Duration(days:1)),lastDate:DateTime(2100),initialDate:starts??DateTime.now());if(d!=null)setDialog(()=>starts=d);}),
        ListTile(contentPadding:EdgeInsets.zero,title:Text(expires==null?'Expiry: no expiry':'Expires: ${expires!.toLocal()}'),trailing:const Icon(Symbols.event_busy_rounded),onTap:()async{final d=await showDatePicker(context:ctx,firstDate:DateTime.now(),lastDate:DateTime(2100),initialDate:expires??DateTime.now().add(const Duration(days:30)));if(d!=null)setDialog(()=>expires=d.add(const Duration(days:1)));}),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Active'),value:active,onChanged:(v)=>setDialog(() { active=v; })),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Create code'))],
    )));
    if(ok!=true)return;
    final normalized=code.text.trim().toUpperCase();
    final amount=double.tryParse(value.text.trim());
    final max=int.tryParse(maxUses.text.trim());
    final per=int.tryParse(perUser.text.trim());
    if(!RegExp(r'^[A-Z0-9_-]{3,32}$').hasMatch(normalized)||amount==null||amount<=0||
      (discountType=='percent'&&amount>=100)||(per==null||per<1)||(maxUses.text.trim().isNotEmpty&&(max==null||max<1))||
      (applies=='specific_item'&&targetId==null)||(discountType=='fixed'&&payment!=currency)) {
      _message('Check the code, discount, product and usage limits.'); return;
    }
    await _run(()=>_service.adminInsert('promo_codes',{
      'code':normalized,'description':description.text.trim(),'discount_type':discountType,
      'discount_value':amount,'discount_currency':currency,'applies_to':applies,
      'target_item_id':applies=='specific_item'?targetId:null,'payment_scope':payment,
      'starts_at':starts?.toUtc().toIso8601String(),'expires_at':expires?.toUtc().toIso8601String(),
      'max_uses':max,'per_user_limit':per,'is_active':active,
    }));
  }

  Future<void> _run(Future<void> Function() action) async {
    try { await action(); if(mounted){_message('Saved successfully.');await _load();} }
    catch(e){_message(e.toString().replaceFirst('Exception: ',''));}
  }
  Future<void> _toggle(Map<String,dynamic> item) async =>
    _run(()=>_service.adminUpdate('promo_codes',item['id'].toString(),{'is_active':item['is_active']!=true}));
  Future<void> _delete(Map<String,dynamic> item) async {
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Delete promo code?'),
      content:const Text('Existing orders keep their recorded discount. The code can no longer be redeemed.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Delete'))],
    ));
    if(yes==true) await _run(()=>_service.adminDelete('promo_codes',item['id'].toString()));
  }
  void _message(String value){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(value)));}

  @override
  Widget build(BuildContext context) {
    if(_loading)return const Center(child:CircularProgressIndicator());
    if(_error!=null)return Center(child:Column(mainAxisSize:MainAxisSize.min,children:[Text(_error!,textAlign:TextAlign.center),const SizedBox(height:12),FilledButton(onPressed:_load,child:const Text('Retry'))]));
    return RefreshIndicator(onRefresh:_load,child:ListView(padding:const EdgeInsets.all(16),children:[
      Row(children:[const Expanded(child:Text('Promo codes',style:TextStyle(fontSize:21,fontWeight:FontWeight.w800))),FilledButton.icon(onPressed:_create,icon:const Icon(Symbols.add_rounded),label:const Text('Create'))]),
      const SizedBox(height:8),
      const Text('Create percentage or fixed discounts, limit them to selected products, and control validity and usage.'),
      const SizedBox(height:14),
      if(_codes.isEmpty) const Card(child:Padding(padding:EdgeInsets.all(20),child:Text('No promo codes created yet.'))),
      for(final p in _codes) Card(child:ListTile(
        leading:const Icon(Symbols.local_offer_rounded),
        title:Text((p['code']??'').toString(),style:const TextStyle(fontWeight:FontWeight.w800)),
        subtitle:Text('${p['discount_type']=='percent'?' ${p['discount_value']}%':'${p['discount_value']} ${p['discount_currency']}'} off · ${_targetName(p)} · ${p['payment_scope']} · ${p['is_active']==true?'Active':'Disabled'}'),
        isThreeLine:true,
        trailing:PopupMenuButton<String>(onSelected:(v)=>v=='toggle'?_toggle(p):_delete(p),itemBuilder:(_)=>[
          PopupMenuItem(value:'toggle',child:Text(p['is_active']==true?'Disable':'Enable')),
          const PopupMenuItem(value:'delete',child:Text('Delete')),
        ]),
      )),
    ]));
  }
}
