import 'package:flutter/material.dart';
import 'commerce_pages.dart';
import '../services/voidcore_auth.dart';

class MyPaymentsPage extends StatefulWidget {
  const MyPaymentsPage({super.key});
  @override State<MyPaymentsPage> createState()=>_MyPaymentsPageState();
}

class _MyPaymentsPageState extends State<MyPaymentsPage> {
  List<Map<String,dynamic>> payments=[];
  @override void initState(){super.initState();_load();}
  Future<void> _load() async {
    final values=await CommerceLocalStore.records(CommerceLocalStore.paymentsKey);
    final user=await VoidcoreAuthService().currentUser();
    final id=(user?['id']??'guest').toString();
    if(mounted)setState(()=>payments=values.where((e)=>e['ownerId']==id).toList());
  }

  @override Widget build(BuildContext context) {
    final scheme=Theme.of(context).colorScheme;
    return Scaffold(
      appBar:AppBar(title:const Text('My Payments'),actions:[IconButton(onPressed:_load,icon:const Icon(Icons.refresh_rounded))]),
      body:payments.isEmpty
        ? Center(child:Padding(padding:const EdgeInsets.all(28),child:Column(mainAxisSize:MainAxisSize.min,children:[
            Icon(Icons.receipt_long_rounded,size:54,color:scheme.primary),
            const SizedBox(height:16),
            Text('Payment History',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800)),
            const SizedBox(height:8),
            Text('No local payment drafts yet. Only payment records associated with your account should appear here.',
              textAlign:TextAlign.center,style:TextStyle(color:scheme.onSurfaceVariant)),
            const SizedBox(height:16),
            const _PaymentNotice(),
          ])))
        : ListView(padding:const EdgeInsets.all(16),children:[
            for(final item in payments)Card(child:ListTile(
              leading:const Icon(Icons.payments_rounded),
              title:Text((item['product']??'Payment').toString()),
              subtitle:Text((item['id']??'').toString()+' · '+(item['status']??'').toString()),
              trailing:Text((item['price']??0).toString()+' T'),
            )),
            const _PaymentNotice(),
          ]),
    );
  }
}

class _PaymentNotice extends StatelessWidget {
  const _PaymentNotice();
  @override Widget build(BuildContext context)=>Container(
    padding:const EdgeInsets.all(13),
    decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha:.5),borderRadius:BorderRadius.circular(13)),
    child:const Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Icon(Icons.info_outline_rounded,size:20),SizedBox(width:10),
      Expanded(child:Text('این‌ها پیش‌نویس‌های محلی هستند. دریافت رسید، پرداخت واقعی و تأیید ادمین تا اتصال سرویس پرداخت فعال نیست.')),
    ]),
  );
}
