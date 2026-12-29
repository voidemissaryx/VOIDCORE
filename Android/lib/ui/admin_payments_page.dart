import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/monetization_service.dart';
import 'app_motion.dart';

class AdminPaymentsPage extends StatefulWidget {
  const AdminPaymentsPage({super.key});
  @override
  State<AdminPaymentsPage> createState()=>_AdminPaymentsPageState();
}
class _AdminPaymentsPageState extends State<AdminPaymentsPage>{
  final _service=MonetizationService();
  bool _loading=true,_busy=false;
  String? _error;
  List<Map<String,dynamic>> _orders=[];
  @override
  void initState(){super.initState();_load();}
  Future<void> _load()async{
    setState(() {_loading=true;_error=null;});
    try{
      final rows=await _service.adminList('orders',query:'select=*,payments(*,payment_methods(*)),subscription_plans(name),vcoin_packages(name,base_vcoins,bonus_vcoins)&order=created_at.desc&limit=100');
      if(mounted)setState(() {_orders=rows;_error=null;});
    }catch(e){if(mounted)setState(()=>_error=e.toString().replaceFirst('Exception: ',''));}
    if(mounted)setState(()=>_loading=false);
  }
  Future<void> _review(Map<String,dynamic> order,bool approve)async{
    String? reason;
    if(!approve){
      final c=TextEditingController();
      final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('Reject payment'),
        content:TextField(controller:c,maxLines:3,decoration:const InputDecoration(labelText:'Reason for rejection')),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Reject'))],
      ));
      if(yes!=true)return;
      reason=c.text.trim().isEmpty?'Payment could not be verified.':c.text.trim();
    }else{
      final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('Approve payment?'),
        content:const Text('The order will be completed and the subscription or VCoins will be credited immediately.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Approve'))],
      ));
      if(yes!=true)return;
    }
    setState(()=>_busy=true);
    try{
      await _service.reviewCashOrder(orderId:order['id'].toString(),approve:approve,reason:reason);
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(approve?'Payment approved.':'Payment rejected.')));
      await _load();
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString().replaceFirst('Exception: ',''))));}
    if(mounted)setState(()=>_busy=false);
  }
  Future<void> _openReceipt(String path)async{
    try{
      final url=await _service.createReceiptSignedUrl(path);
      await launchUrl(Uri.parse(url),mode:LaunchMode.externalApplication);
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString().replaceFirst('Exception: ',''))));}
  }
  @override
  Widget build(BuildContext context){
    if(_loading)return const Center(child:CircularProgressIndicator());
    if(_error!=null)return Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[Text(_error!,textAlign:TextAlign.center),const SizedBox(height:12),FilledButton(onPressed:_load,child:const Text('Retry'))])));
    if(_orders.isEmpty)return RefreshIndicator(onRefresh:_load,child:ListView(children:[const SizedBox(height:160),const Icon(Symbols.verified_rounded,size:48),const SizedBox(height:12),const Center(child:Text('No payments waiting for review.'))]));
    return Stack(children:[RefreshIndicator(onRefresh:_load,child:ListView(padding:const EdgeInsets.all(16),children:[
      Text('Pending payments',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800)),
      const SizedBox(height:12),
      for(var index=0;index<_orders.length;index++)
        AppStaggeredEntrance(
          key:ValueKey('admin-order-${_orders[index]['id']}'),
          index:index,
          child:_orderCard(_orders[index]),
        ),
    ])),if(_busy)const Positioned.fill(child:ColoredBox(color:Color(0x55000000),child:Center(child:CircularProgressIndicator())))]);
  }
  Widget _orderCard(Map<String,dynamic> order){
    final rawPayment=order['payments'];
    final payment=rawPayment is Map
        ? Map<String,dynamic>.from(rawPayment)
        : rawPayment is List && rawPayment.isNotEmpty
            ? Map<String,dynamic>.from(rawPayment.first as Map)
            : <String,dynamic>{};
    final method=payment['payment_methods'] is Map?Map<String,dynamic>.from(payment['payment_methods']):<String,dynamic>{};
    final plan=order['subscription_plans'] is Map?Map<String,dynamic>.from(order['subscription_plans']):<String,dynamic>{};
    final pack=order['vcoin_packages'] is Map?Map<String,dynamic>.from(order['vcoin_packages']):<String,dynamic>{};
    final item=order['item_type']=='subscription'?(plan['name']??'Subscription').toString():(pack['name']??'VCoin package').toString();
    final receipt=payment['receipt_path']?.toString();
    return Card(margin:const EdgeInsets.only(bottom:12),child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[const Icon(Symbols.receipt_long_rounded),const SizedBox(width:8),Expanded(child:Text(item,style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w800))),Text('${order['amount_cash']??'—'}',style:const TextStyle(fontWeight:FontWeight.w800))]),
      const SizedBox(height:8),
      Text('Order: ${order['id']}'),
      Text('User: ${order['user_id']}'),
      if(method.isNotEmpty)Text('Payment: ${method['display_name']} · ${method['card_number']}'),
      Text('Created: ${order['created_at']??''}'.replaceFirst('T',' ').split('.').first),
      const SizedBox(height:10),
      if(receipt!=null&&receipt.isNotEmpty)
        OutlinedButton.icon(onPressed:()=>_openReceipt(receipt),icon:const Icon(Symbols.open_in_new_rounded),label:const Text('Open payment receipt'))
      else
        const Text('Receipt not uploaded',style:TextStyle(color:Colors.orange)),
      const SizedBox(height:8),
      if(order['status']=='pending_review') Row(children:[
        Expanded(child:OutlinedButton(onPressed:_busy?null:()=>_review(order,false),child:const Text('Reject'))),
        const SizedBox(width:10),
        Expanded(child:FilledButton(onPressed:_busy||receipt==null?null:()=>_review(order,true),child:const Text('Approve'))),
      ]) else
        Align(alignment:Alignment.centerRight,child:Chip(label:Text((order['status']??'unknown').toString().replaceAll('_',' ')))),

    ])));
  }
}
