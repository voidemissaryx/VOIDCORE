import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/voidcore_auth.dart';
import 'admin_users_page.dart';
import 'admin_store_page.dart';
import 'admin_payments_page.dart';
import 'app_motion.dart';

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});
  @override
  State<AdminDashboardPage> createState()=>_AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage>{
  bool _loading=true;
  String? _error;
  Map<String,dynamic> _permissions={};
  int _selected=0;

  @override
  void initState(){super.initState();_load();}
  Future<void> _load()async{
    if(mounted)setState(() {_loading=true;_error=null;});
    try{
      final data=await VoidcoreAuthService().adminRequest({'action':'my-access'});
      final p=data['permissions'];
      if(mounted)setState(()=>_permissions=p is Map?Map<String,dynamic>.from(p):{});
    }catch(e){if(mounted)_error=e.toString().replaceFirst('Exception: ','');}
    if(mounted)setState(()=>_loading=false);
  }
  bool _can(String key)=>_permissions['full_access']==true||_permissions[key]==true;
  @override
  Widget build(BuildContext context){
    if(_loading)return const Scaffold(body:Center(child:CircularProgressIndicator()));
    if(_error!=null||!_can('show_admin_panel'))return Scaffold(
      appBar:AppBar(title:const Text('VOIDCORE Admin')),
      body:Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
        const Icon(Symbols.lock_rounded,size:44),const SizedBox(height:12),
        Text(_error??'You do not have permission to access the admin panel.',textAlign:TextAlign.center),
        const SizedBox(height:12),OutlinedButton.icon(onPressed:(){setState(()=>_loading=true);_load();},icon:const Icon(Symbols.refresh_rounded),label:const Text('Try again')),
      ]))),
    );

    final sections=<_Section>[
      const _Section('Dashboard',Symbols.dashboard_rounded,_AdminOverview()),
      if(_can('manage_accounts'))const _Section('Accounts',Symbols.group_rounded,AdminUsersPage(showAppBar:false)),
      if(_can('manage_store')||_can('manage_accounts'))const _Section('Store',Symbols.storefront_rounded,AdminStorePage()),
      if(_can('manage_payments')||_can('manage_accounts'))const _Section('Payments & Orders',Symbols.receipt_long_rounded,AdminPaymentsPage()),
    ];
    final index=_selected.clamp(0,sections.length-1).toInt();
    return Scaffold(
      appBar:AppBar(title:Text(sections[index].title),centerTitle:false),
      body:AnimatedSwitcher(
        duration:const Duration(milliseconds:420),
        reverseDuration:const Duration(milliseconds:260),
        switchInCurve:Curves.easeOutCubic,
        switchOutCurve:Curves.easeInCubic,
        transitionBuilder:appBottomUpTransition,
        child:KeyedSubtree(key:ValueKey('admin-section-$index'),child:sections[index].page),
      ),
      bottomNavigationBar:NavigationBar(
        selectedIndex:index,
        onDestinationSelected:(value)=>setState(()=>_selected=value),
        destinations:[for(final s in sections)NavigationDestination(icon:Icon(s.icon),selectedIcon:Icon(s.icon,fill:1),label:s.title)],
      ),
    );
  }
}

class _Section{
  final String title;final IconData icon;final Widget page;
  const _Section(this.title,this.icon,this.page);
}

class _AdminOverview extends StatelessWidget{
  const _AdminOverview();
  @override
  Widget build(BuildContext context){
    final theme=Theme.of(context);
    return ListView(padding:const EdgeInsets.all(20),children:[
      AppStaggeredEntrance(index:0,child:Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(
        borderRadius:BorderRadius.circular(22),
        gradient:LinearGradient(colors:[theme.colorScheme.primary.withValues(alpha:.28),theme.colorScheme.surfaceContainerHigh]),
      ),child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Icon(Symbols.admin_panel_settings_rounded,size:34),
        SizedBox(height:14),Text('VOIDCORE Control Center',style:TextStyle(fontSize:21,fontWeight:FontWeight.w800)),
        SizedBox(height:6),Text('Manage accounts, subscription plans, VCoin packages, payment methods and customer orders.'),
      ]))),
      const SizedBox(height:18),
      AppStaggeredEntrance(index:1,child:_feature(context,Symbols.group_rounded,'Accounts','User balances, wallet adjustments and manual subscription grants.')),
      AppStaggeredEntrance(index:2,child:_feature(context,Symbols.storefront_rounded,'Store','Manage Plus and Pro plans, VCoin packages, payment cards and categories.')),
      AppStaggeredEntrance(index:3,child:_feature(context,Symbols.receipt_long_rounded,'Payments & Orders','Review uploaded receipts and approve or reject pending orders.')),
    ]);
  }
  Widget _feature(BuildContext context,IconData icon,String title,String description)=>Card(
    child:ListTile(leading:Icon(icon,color:Theme.of(context).colorScheme.primary),title:Text(title,style:const TextStyle(fontWeight:FontWeight.w700)),subtitle:Text(description)),
  );
}
