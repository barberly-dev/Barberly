import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

const projectId = 'barberly-1f089';
const forest = Color(0xFF173D35);
const lime = Color(0xFFC6F36B);
const canvas = Color(0xFFF3F6F3);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String? startupError;
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(options: const FirebaseOptions(
        apiKey: 'AIzaSyAqwf_eAxQTXyi2_SIyRQmZW6F4-bo9QlA',
        appId: '1:244303330603:web:d8ab53b06289ac2d4d196e',
        messagingSenderId: '244303330603',
        projectId: projectId,
        authDomain: 'barberly-1f089.firebaseapp.com',
        storageBucket: 'barberly-1f089.firebasestorage.app',
      ));
    }
  } catch (e) { startupError = e.toString(); }
  runApp(OwnerApp(startupError: startupError));
}

class OwnerApp extends StatelessWidget {
  const OwnerApp({super.key, this.startupError});
  final String? startupError;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'BARBERLY — المالك', debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: forest, primary: forest, secondary: lime),
      scaffoldBackgroundColor: canvas,
      appBarTheme: const AppBarTheme(backgroundColor: canvas, foregroundColor: Color(0xFF14211F), elevation: 0),
      cardTheme: CardThemeData(color: Colors.white, elevation: 0, margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFE1E9E3)))),
      inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
    ),
    home: startupError == null ? const AuthGate() : Scaffold(body: Center(child: Padding(
      padding: const EdgeInsets.all(24), child: Text('تعذر تشغيل Firebase\n' + startupError!, textAlign: TextAlign.center)))),
  );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
    stream: FirebaseAuth.instance.authStateChanges(),
    builder: (context, s) {
      if (s.connectionState == ConnectionState.waiting) return const LoadingView('جارٍ التحقق من الجلسة');
      return s.data == null ? const LoginView() : OwnerGuard(user: s.data!);
    });
}

class LoadingView extends StatelessWidget {
  const LoadingView(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
    const CircularProgressIndicator(), const SizedBox(height: 14), Text(label)])));
}

class LoginView extends StatefulWidget {
  const LoginView({super.key});
  @override
  State<LoginView> createState() => _LoginViewState();
}
class _LoginViewState extends State<LoginView> {
  final email = TextEditingController(), password = TextEditingController();
  bool busy = false, hide = true;
  String? error;
  @override
  void dispose() { email.dispose(); password.dispose(); super.dispose(); }
  Future<void> login() async {
    if (email.text.trim().isEmpty || password.text.isEmpty) { setState(() => error = 'أدخل البريد وكلمة المرور.'); return; }
    setState(() { busy = true; error = null; });
    try {
      final c = await FirebaseAuth.instance.signInWithEmailAndPassword(email: email.text.trim(), password: password.text);
      await c.user?.reload();
      if (c.user?.emailVerified != true) {
        await FirebaseAuth.instance.signOut();
        throw FirebaseAuthException(code: 'email-not-verified', message: 'يجب تأكيد البريد الإلكتروني لحساب المالك.');
      }
    } on FirebaseAuthException catch (e) { setState(() => error = e.message ?? 'تعذر تسجيل الدخول.'); }
    catch (e) { setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(body: SafeArea(child: Center(child: SingleChildScrollView(
    padding: const EdgeInsets.all(24), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 430),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(height: 78, alignment: Alignment.center, decoration: BoxDecoration(color: forest, borderRadius: BorderRadius.circular(24)),
        child: const Icon(Icons.content_cut, color: lime, size: 38)),
      const SizedBox(height: 22),
      const Text('BARBERLY', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: forest)),
      const Text('مركز إدارة المنصة', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      const SizedBox(height: 28),
      TextField(controller: email, keyboardType: TextInputType.emailAddress, textDirection: TextDirection.ltr,
        decoration: const InputDecoration(labelText: 'البريد الإلكتروني', prefixIcon: Icon(Icons.email_outlined))),
      const SizedBox(height: 12),
      TextField(controller: password, obscureText: hide, textDirection: TextDirection.ltr, onSubmitted: (_) => login(),
        decoration: InputDecoration(labelText: 'كلمة المرور', prefixIcon: const Icon(Icons.lock_outline),
          suffixIcon: IconButton(onPressed: () => setState(() => hide = !hide), icon: Icon(hide ? Icons.visibility : Icons.visibility_off)))),
      if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.red))),
      const SizedBox(height: 20),
      FilledButton(onPressed: busy ? null : login, child: busy ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('تسجيل الدخول')),
      const SizedBox(height: 16),
      const Text('الدخول مخصص لحساب المالك المعتمد فقط', textAlign: TextAlign.center),
    ]))))));
}

class OwnerGuard extends StatefulWidget {
  const OwnerGuard({super.key, required this.user});
  final User user;
  @override
  State<OwnerGuard> createState() => _OwnerGuardState();
}
class _OwnerGuardState extends State<OwnerGuard> {
  bool checking = true;
  String? error;
  @override
  void initState() { super.initState(); verify(); }
  Future<void> verify() async {
    try {
      await widget.user.reload();
      final u = FirebaseAuth.instance.currentUser;
      if (u == null || !u.emailVerified) throw Exception('يجب تأكيد البريد الإلكتروني.');
      await u.getIdToken(true);
      final d = await FirebaseFirestore.instance.collection('admins').doc(u.uid).get();
      if (d.data()?['role'] != 'owner') throw Exception('هذا الحساب لا يملك صلاحية المالك.');
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
      await FirebaseAuth.instance.signOut();
    } finally { if (mounted) setState(() => checking = false); }
  }
  @override
  Widget build(BuildContext context) => checking ? const LoadingView('التحقق من صلاحيات المالك')
    : error == null ? const OwnerDashboard() : Scaffold(body: Center(child: Text(error!)));
}

class OwnerDashboard extends StatefulWidget {
  const OwnerDashboard({super.key});
  @override
  State<OwnerDashboard> createState() => _OwnerDashboardState();
}
class _OwnerDashboardState extends State<OwnerDashboard> {
  int tab = 0;
  bool loading = true;
  String? error;
  String search = '';
  List<Map<String,dynamic>> profiles = [], shops = [], reservations = [], logs = [];
  final titles = const ['نظرة عامة','المحلات','الحسابات','الحجوزات','الاشتراكات','سجل العمليات','التقارير','التحديثات','حالة النظام'];
  final icons = const [Icons.dashboard,Icons.store,Icons.people,Icons.calendar_month,Icons.card_membership,Icons.receipt_long,Icons.bar_chart,Icons.system_update,Icons.monitor_heart];
  @override
  void initState() { super.initState(); refresh(); }

  Future<void> refresh() async {
    setState(() { loading = true; error = null; });
    try {
      final db = FirebaseFirestore.instance;
      final result = await Future.wait([
        db.collection('profiles').get(), db.collection('shops').get(),
        db.collection('adminAuditLogs').orderBy('createdAt', descending: true).limit(100).get(),
      ]);
      final p = result[0].docs.map((d) => {'id':d.id,...d.data()}).toList();
      final s = result[1].docs.map((d) => {'id':d.id,...d.data()}).toList();
      final l = result[2].docs.map((d) => {'id':d.id,...d.data()}).toList();
      final q = <Map<String,dynamic>>[];
      for (final shop in s) {
        final docs = await db.collection('shops').doc(shop['id']).collection('reservations').get();
        for (final d in docs.docs) { q.add({'id':d.id,'shopId':shop['id'],'shopName':shop['name']??'—',...d.data()}); }
      }
      if (!mounted) return;
      setState(() { profiles=p; shops=s; logs=l; reservations=q; loading=false; });
    } catch (e) {
      if (mounted) setState(() { loading=false; error=prettyError(e); });
    }
  }
  String prettyError(Object e) {
    final v=e.toString();
    if(v.contains('permission-denied')) return 'رفضت قواعد Firestore الوصول. تحقق من صلاحية المالك.';
    if(v.contains('network')) return 'تعذر الاتصال بالإنترنت. أعد المحاولة.';
    return v;
  }
  void message(String v,{bool bad=false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor:bad?Colors.red.shade800:const Color(0xFF14211F),content:Text(v)));
  }
  List<Map<String,dynamic>> filtered(List<Map<String,dynamic>> source) {
    final q=search.trim().toLowerCase();
    if(q.isEmpty)return source;
    return source.where((m)=>m.values.any((v)=>v.toString().toLowerCase().contains(q))).toList();
  }
  Future<void> confirm(String title,String body,Future<void> Function() run) async {
    final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(title),content:Text(body),actions:[
      TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),
      FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('تأكيد')),
    ]));
    if(ok==true){try{await run();}catch(e){message(prettyError(e),bad:true);}}
  }
  Future<void> shopArchive(Map<String,dynamic> shop,bool archive) async {
    final db=FirebaseFirestore.instance, id=shop['id'] as String, actor=FirebaseAuth.instance.currentUser!.uid;
    await db.runTransaction((tx) async {
      final ref=db.collection('shops').doc(id), queue=ref.collection('meta').doc('queue');
      final snap=await tx.get(ref), q=await tx.get(queue);
      if(!snap.exists)throw Exception('المحل غير موجود.');
      if(archive&&((q.data()?['activeCount'] as num?)?.toInt()??0)>0)throw Exception('لا يمكن حذف المحل لوجود حجوزات نشطة. أنهِ الطابور أولاً.');
      final before=snap.data()??{}, status=archive?'deleted':'active';
      tx.update(ref,{'platformStatus':status,'status':'closed','updatedAt':FieldValue.serverTimestamp(),'updatedBy':actor});
      final log=db.collection('adminAuditLogs').doc();
      tx.set(log,{'action':archive?'shop.archive':'shop.restore','targetType':'shop','targetId':id,'actorUid':actor,'createdAt':FieldValue.serverTimestamp(),
        'before':{'platformStatus':before['platformStatus']??'active','status':before['status']??'closed'},'after':{'platformStatus':status,'status':'closed'}});
    });
    message(archive?'حُذف المحل من المنصة مع الاحتفاظ بسجلاته.':'استُعيد المحل وسيبقى مغلقاً حتى تفتحه.');
    await refresh();
  }
  Future<void> accountStatus(Map<String,dynamic> p,String status) async {
    final uid=p['id'] as String, actor=FirebaseAuth.instance.currentUser!.uid;
    if(uid==actor)throw Exception('لا يمكن حذف حساب المالك أو تعليقه.');
    final db=FirebaseFirestore.instance, ref=db.collection('profiles').doc(uid);
    await db.runTransaction((tx)async{
      final snap=await tx.get(ref);if(!snap.exists)throw Exception('الحساب غير موجود.');
      final before=snap.data()?['platformStatus']??'active';
      tx.update(ref,{'platformStatus':status,'updatedAt':FieldValue.serverTimestamp()});
      final log=db.collection('adminAuditLogs').doc();
      tx.set(log,{'action':status=='deleted'?'account.delete':status=='suspended'?'account.suspend':before=='deleted'?'account.restore':'account.reactivate',
        'targetType':'account','targetId':uid,'actorUid':actor,'createdAt':FieldValue.serverTimestamp(),
        'before':{'platformStatus':before},'after':{'platformStatus':status}});
    });
    message(status=='deleted'?'حُذف الحساب من BARBERLY دون حذف مستخدم Firebase.':status=='suspended'?'تم تعليق الحساب داخل BARBERLY.':'تمت إعادة تفعيل الحساب.');
    await refresh();
  }
  Future<void> reservationTransition(Map<String,dynamic> r,String next) async {
    final db=FirebaseFirestore.instance, shopId=r['shopId'] as String, id=r['id'] as String, actor=FirebaseAuth.instance.currentUser!.uid;
    final ref=db.collection('shops').doc(shopId).collection('reservations').doc(id);
    final meta=db.collection('shops').doc(shopId).collection('meta').doc('queue');
    final pub=db.collection('shops').doc(shopId).collection('publicQueue').doc(id);
    await db.runTransaction((tx)async{
      final snap=await tx.get(ref);if(!snap.exists)throw Exception('الحجز غير موجود.');
      final before=snap.data()!, current=before['status'];
      const allowed={'waiting':['called','cancelled','skipped'],'called':['serving','cancelled','skipped'],'serving':['completed']};
      if(!(allowed[current]??const <String>[]).contains(next))throw Exception('انتقال الحالة غير مسموح.');
      final terminal=['completed','cancelled','skipped'].contains(next);
      DocumentSnapshot<Map<String,dynamic>>? ms, activeSnap;
      DocumentReference<Map<String,dynamic>>? activeRef;
      if(terminal){
        ms=await tx.get(meta);
        final count=(ms.data()?['activeCount'] as num?)?.toInt();
        if(count==null||count<=0)throw Exception('عداد الطابور غير متوافق؛ أوقفنا العملية.');
        final customer=before['customerId'];
        if(customer is String&&customer.isNotEmpty){
          activeRef=db.collection('activeReservations').doc(customer);activeSnap=await tx.get(activeRef);
          final a=activeSnap.data();
          if(!activeSnap.exists||a?['shopId']!=shopId||a?['reservationId']!=id||a?['customerId']!=customer)throw Exception('مرجع الدور النشط غير متطابق.');
        }
      }
      final changes=<String,dynamic>{'status':next,'updatedAt':FieldValue.serverTimestamp(),'updatedBy':actor};
      if(next=='called')changes['calledAt']=FieldValue.serverTimestamp();
      if(next=='serving')changes['startedAt']=FieldValue.serverTimestamp();
      if(next=='completed')changes['completedAt']=FieldValue.serverTimestamp();
      tx.update(ref,changes);
      if(terminal){
        tx.delete(pub);if(activeRef!=null)tx.delete(activeRef);
        tx.update(meta,{'activeCount':(ms!.data()!['activeCount'] as num).toInt()-1,'lastTransitionReservationId':id,'updatedAt':FieldValue.serverTimestamp()});
      }else{tx.update(pub,{'queueNumber':before['queueNumber'],'status':next,'updatedAt':FieldValue.serverTimestamp()});}
      final log=db.collection('adminAuditLogs').doc();
      tx.set(log,{'action':'reservation.transition','targetType':'reservation','targetId':shopId+'/'+id,'actorUid':actor,'createdAt':FieldValue.serverTimestamp(),
        'before':{'status':current,'queueNumber':before['queueNumber']},'after':{'status':next,'queueNumber':before['queueNumber']}});
    });
    message('تم تحديث حالة الحجز.');await refresh();
  }

  Future<void> setShopStatus(Map<String,dynamic> s,String status) async {
    final db=FirebaseFirestore.instance,id=s['id'] as String,actor=FirebaseAuth.instance.currentUser!.uid;
    await db.runTransaction((tx)async{
      final ref=db.collection('shops').doc(id),snap=await tx.get(ref);
      if(!snap.exists)throw Exception('المحل غير موجود.');
      final before=snap.data()?['status']??'closed';
      tx.update(ref,{'status':status,'updatedAt':FieldValue.serverTimestamp(),'updatedBy':actor});
      final log=db.collection('adminAuditLogs').doc();
      tx.set(log,{'action':'shop.update','targetType':'shop','targetId':id,'actorUid':actor,'createdAt':FieldValue.serverTimestamp(),
        'before':{'status':before},'after':{'status':status}});
    });
    message(status=='open'?'تم فتح المحل.':'تم إغلاق المحل.');await refresh();
  }

  Future<void> editShop(Map<String,dynamic> s) async {
    final name=TextEditingController(text:(s['name']??'').toString());
    final city=TextEditingController(text:(s['city']??'').toString());
    final phone=TextEditingController(text:(s['phone']??'').toString());
    final minutes=TextEditingController(text:(s['averageServiceMinutes']??20).toString());
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('تعديل بيانات المحل'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:name,decoration:const InputDecoration(labelText:'اسم المحل')),
        TextField(controller:city,decoration:const InputDecoration(labelText:'المدينة')),
        TextField(controller:phone,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'الهاتف')),
        TextField(controller:minutes,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'متوسط الخدمة بالدقائق')),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('حفظ'))],
    ));
    if(ok!=true)return;
    final n=int.tryParse(minutes.text.trim());
    if(name.text.trim().length<2||city.text.trim().length<2||n==null||n<5||n>120)throw Exception('تحقق من البيانات ومتوسط الخدمة بين 5 و120 دقيقة.');
    final db=FirebaseFirestore.instance,id=s['id'] as String,actor=FirebaseAuth.instance.currentUser!.uid;
    await db.runTransaction((tx)async{
      final ref=db.collection('shops').doc(id),snap=await tx.get(ref);
      if(!snap.exists)throw Exception('المحل غير موجود.');
      final before=snap.data()!;
      final after={'name':name.text.trim(),'city':city.text.trim(),'phone':phone.text.trim(),'averageServiceMinutes':n};
      tx.update(ref,{...after,'updatedAt':FieldValue.serverTimestamp(),'updatedBy':actor});
      final log=db.collection('adminAuditLogs').doc();
      tx.set(log,{'action':'shop.update','targetType':'shop','targetId':id,'actorUid':actor,'createdAt':FieldValue.serverTimestamp(),
        'before':{'name':before['name'],'city':before['city'],'phone':before['phone'],'averageServiceMinutes':before['averageServiceMinutes']},'after':after});
    });
    message('تم تحديث بيانات المحل.');await refresh();
  }

  Future<void> editAccount(Map<String,dynamic> p) async {
    final name=TextEditingController(text:(p['displayName']??'').toString());
    final phone=TextEditingController(text:(p['phoneNumber']??'').toString());
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('تعديل بيانات الحساب'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:name,decoration:const InputDecoration(labelText:'الاسم')),
        TextField(controller:phone,keyboardType:TextInputType.phone,textDirection:TextDirection.ltr,
          decoration:const InputDecoration(labelText:'الهاتف +213XXXXXXXXX')),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('حفظ'))],
    ));
    if(ok!=true)return;
    if(name.text.trim().length<2||!RegExp(r'^\+213[0-9]{9}
    return PopScope(
      canPop: tab == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && tab != 0) setState(() => tab = 0);
      },
      child: Directionality(textDirection:TextDirection.rtl,child:Scaffold(
      appBar:AppBar(title:Text('BARBERLY · '+titles[tab]),actions:[
        IconButton(tooltip:'تحديث',onPressed:loading?null:refresh,icon:const Icon(Icons.refresh)),
        IconButton(tooltip:'خروج',onPressed:()=>FirebaseAuth.instance.signOut(),icon:const Icon(Icons.logout)),
      ]),
      body:Row(children:[
        if(wide)NavigationRail(backgroundColor:Colors.white,selectedIndex:tab,labelType:NavigationRailLabelType.all,
          onDestinationSelected:(i)=>setState(()=>tab=i),
          destinations:[for(var i=0;i<titles.length;i++)NavigationRailDestination(icon:Icon(icons[i]),label:Text(titles[i]))]),
        Expanded(child:Column(children:[
          if(!wide)SizedBox(height:68,child:ListView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.all(8),
            children:[for(var i=0;i<titles.length;i++)Padding(padding:const EdgeInsets.symmetric(horizontal:4),child:ChoiceChip(
              selected:tab==i,label:Text(titles[i]),avatar:Icon(icons[i],size:17),onSelected:(_)=>setState(()=>tab=i)))])),
          if(tab>=1&&tab<=4)Padding(padding:const EdgeInsets.all(10),child:TextField(
            onChanged:(v)=>setState(()=>search=v),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'بحث بالاسم أو الهاتف أو المعرّف'))),
          Expanded(child:loading?const Center(child:CircularProgressIndicator()):error!=null
            ?Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
              Text(error!,textAlign:TextAlign.center),const SizedBox(height:14),FilledButton(onPressed:refresh,child:const Text('إعادة المحاولة'))])))
            :page()),
        ])),
      ]),
    )));
  }
  Widget page(){
    switch(tab){case 0:return overview();case 1:return shopPage();case 2:return accountPage();case 3:return reservationPage();case 4:return subscriptionPage();case 5:return auditPage();case 6:return reportsPage();case 7:return updatesPage();default:return systemPage();}
  }
  Widget overview(){
    final liveShops=shops.where((s)=>(s['platformStatus']??'active')!='deleted').length;
    final liveProfiles=profiles.where((p)=>(p['platformStatus']??'active')=='active').length;
    final queue=reservations.where((r)=>['waiting','called','serving'].contains(r['status'])).length;
    return ListView(padding:const EdgeInsets.all(14),children:[
      Container(padding:const EdgeInsets.all(22),decoration:BoxDecoration(color:forest,borderRadius:BorderRadius.circular(22)),
        child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('مرحباً بك في مركز الإدارة',style:TextStyle(color:Colors.white,fontSize:20,fontWeight:FontWeight.w900)),
          SizedBox(height:8),Text('إدارة منصة BARBERLY من تطبيق Flutter أصلي.',style:TextStyle(color:Colors.white70))])),
      const SizedBox(height:14),
      GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:MediaQuery.sizeOf(context).width>600?4:2,
        crossAxisSpacing:9,mainAxisSpacing:9,childAspectRatio:1.5,children:[
          StatCard('المحلات النشطة',liveShops.toString(),Icons.store),
          StatCard('الحسابات النشطة',liveProfiles.toString(),Icons.people),
          StatCard('الطابور الحالي',queue.toString(),Icons.groups),
          StatCard('الحجوزات الكلية',reservations.length.toString(),Icons.calendar_month),
        ]),
      const SizedBox(height:16),const Text('اختصارات الإدارة',style:TextStyle(fontWeight:FontWeight.w900,fontSize:17)),
      for(final item in [(1,'إدارة المحلات',Icons.store),(2,'إدارة الحسابات',Icons.people),(3,'متابعة الحجوزات',Icons.calendar_month),(5,'سجل العمليات',Icons.receipt_long)])
        Card(child:ListTile(onTap:()=>setState(()=>tab=item.$1),leading:Icon(item.$3,color:forest),title:Text(item.$2,style:const TextStyle(fontWeight:FontWeight.w800)),trailing:const Icon(Icons.chevron_left))),
    ]);
  }
  Widget shopPage()=>cardList(filtered(shops).map((s){
    final deleted=s['platformStatus']=='deleted';
    final active=reservations.where((r)=>r['shopId']==s['id']&&['waiting','called','serving'].contains(r['status'])).length;
    return RecordCard(title:(s['name']??'محل بلا اسم').toString(),sub:(s['city']??'—').toString()+' · '+(s['phone']??'—').toString()+'\nID: '+s['id'].toString(),
      status:deleted?'محذوف':(s['status']??'مغلق').toString(),icon:Icons.store,actions:[
        if(!deleted)ActionButton('تعديل',Icons.edit,()=>editShop(s)),
        if(!deleted)ActionButton((s['status']=='open'?'إغلاق المحل':'فتح المحل'),Icons.store,()=>confirm('تغيير حالة المحل','هل تريد تغيير حالة المحل؟',()=>setShopStatus(s,s['status']=='open'?'closed':'open'))),
        if(!deleted)ActionButton('حذف',Icons.delete,()=>confirm('حذف المحل','سيُخفى المحل مع الاحتفاظ بسجلاته. الحجوزات النشطة: '+active.toString(),()=>shopArchive(s,true)),danger:true),
        if(deleted)ActionButton('استعادة',Icons.restore,()=>confirm('استعادة المحل','سيبقى مغلقاً حتى تفتحه.',()=>shopArchive(s,false))),
      ]);
  }).toList());
  Widget accountPage()=>cardList(filtered(profiles).map((p){
    final id=p['id'].toString(), self=id==FirebaseAuth.instance.currentUser?.uid;
    final status=(p['platformStatus']??'active').toString(), deleted=status=='deleted', suspended=status=='suspended';
    return RecordCard(title:(p['displayName']??'حساب').toString(),sub:(p['role']??'—').toString()+' · '+(p['phoneNumber']??'—').toString()+'\nUID: '+id,
      status:deleted?'محذوف':suspended?'معلّق':'نشط',icon:Icons.person,actions:self?[]:[
        if(!deleted)ActionButton('تعديل',Icons.edit,()=>editAccount(p)),
        if(!deleted&&!suspended)ActionButton('تعليق',Icons.pause,()=>confirm('تعليق الحساب','سيُمنع من خدمات BARBERLY دون تعطيل Firebase.',()=>accountStatus(p,'suspended')),danger:true),
        if(suspended)ActionButton('تفعيل',Icons.check_circle,()=>confirm('تفعيل الحساب','إعادة السماح باستخدام المنصة؟',()=>accountStatus(p,'active'))),
        if(!deleted)ActionButton('حذف',Icons.delete,()=>confirm('حذف الحساب','حذف داخل BARBERLY فقط دون حذف مستخدم Firebase.',()=>accountStatus(p,'deleted')),danger:true),
        if(deleted)ActionButton('استعادة',Icons.restore,()=>confirm('استعادة الحساب','إعادة الحساب إلى المنصة؟',()=>accountStatus(p,'active'))),
      ]);
  }).toList());
  Widget reservationPage()=>cardList(filtered(reservations).map((r){
    final status=(r['status']??'').toString();
    final options=switch(status){'waiting'=>['called','cancelled','skipped'],'called'=>['serving','cancelled','skipped'],'serving'=>['completed'],_=> <String>[]};
    return RecordCard(title:(r['customerName']??r['displayName']??'زبون').toString()+' · #'+(r['queueNumber']??'—').toString(),
      sub:(r['shopName']??'').toString()+' · '+(r['customerPhone']??r['phoneNumber']??'—').toString()+'\n'+r['id'].toString(),
      status:statusLabel(status),icon:Icons.confirmation_number,
      actions:[for(final next in options)ActionButton(statusLabel(next),Icons.sync,()=>confirm('تغيير حالة الحجز','تغيير الحالة إلى '+statusLabel(next)+'؟',()=>reservationTransition(r,next)))]);
  }).toList());
  Widget subscriptionPage()=>cardList(filtered(shops).map((s)=>RecordCard(
    title:(s['name']??'محل').toString(),sub:'الخطة: '+statusLabel((s['plan']??'—').toString())+' · نهاية الاشتراك: '+dateValue(s['subscriptionEndsAt']??s['trialEndsAt']),
    status:statusLabel((s['subscriptionStatus']??'غير محدد').toString()),icon:Icons.card_membership,
    actions:[ActionButton('إدارة الاشتراك',Icons.edit_calendar,()=>editSubscription(s))],
  )).toList());
  Widget auditPage()=>ListView.separated(padding:const EdgeInsets.all(12),itemCount:logs.length,separatorBuilder:(_,__)=>const SizedBox(height:7),
    itemBuilder:(c,i){final l=logs[i];return Card(child:ListTile(leading:const Icon(Icons.history,color:forest),
      title:Text((l['action']??'عملية').toString(),style:const TextStyle(fontWeight:FontWeight.w800)),
      subtitle:Text((l['targetType']??'').toString()+' · '+(l['targetId']??'').toString()+'\n'+dateValue(l['createdAt'])),isThreeLine:true));});
  Widget reportsPage(){
    final rated=shops.where((s)=>(s['ratingCount'] as num? ?? 0)>0).toList();
    final totalRatings=rated.fold<int>(0,(sum,s)=>sum+((s['ratingCount'] as num?)??0).toInt());
    final totalStars=rated.fold<int>(0,(sum,s)=>sum+((s['ratingTotal'] as num?)??0).toInt());
    final average=totalRatings==0?'—':(totalStars/totalRatings).toStringAsFixed(2);
    final completed=reservations.where((r)=>r['status']=='completed').length;
    final cancelled=reservations.where((r)=>r['status']=='cancelled').length;
    return ListView(padding:const EdgeInsets.all(12),children:[
      const Text('تقارير المنصة',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),
      const SizedBox(height:12),
      GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,crossAxisSpacing:8,mainAxisSpacing:8,childAspectRatio:1.5,children:[
        StatCard('إجمالي التقييمات',totalRatings.toString(),Icons.star),
        StatCard('متوسط التقييم',average,Icons.grade),
        StatCard('حجوزات مكتملة',completed.toString(),Icons.check_circle),
        StatCard('حجوزات ملغاة',cancelled.toString(),Icons.cancel),
      ]),
      const SizedBox(height:14),
      const Text('تقييمات المحلات',style:TextStyle(fontWeight:FontWeight.w900,fontSize:16)),
      const SizedBox(height:8),
      for(final s in rated)RecordCard(title:(s['name']??'محل').toString(),
        sub:'عدد التقييمات: '+(s['ratingCount']??0).toString()+' · مجموع النجوم: '+(s['ratingTotal']??0).toString(),
        status:(((s['ratingTotal'] as num?)??0)/((s['ratingCount'] as num?)??1)).toStringAsFixed(1)+' / 5',
        icon:Icons.star),
    ]);
  }
  Widget updatesPage()=>FutureBuilder<List<DocumentSnapshot<Map<String,dynamic>>>>(
    future:Future.wait([
      FirebaseFirestore.instance.collection('appUpdates').doc('barber').get(),
      FirebaseFirestore.instance.collection('appUpdates').doc('customer').get(),
    ]),
    builder:(ctx,s){
      if(s.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());
      if(s.hasError)return Center(child:Text('تعذر قراءة بيانات التحديثات: '+s.error.toString()));
      final docs=s.data??[];
      return ListView(padding:const EdgeInsets.all(12),children:[
        const Text('إصدارات تطبيقات BARBERLY',style:TextStyle(fontWeight:FontWeight.w900,fontSize:18)),
        const SizedBox(height:12),
        for(var i=0;i<docs.length;i++)RecordCard(
          title:i==0?'تطبيق الحلاق':'تطبيق الزبون',
          sub:'الإصدار: '+(docs[i].data()?['latestVersion']??docs[i].data()?['version']??'غير منشور').toString()+
            '\\nرقم البناء: '+(docs[i].data()?['buildNumber']??'—').toString(),
          status:docs[i].exists?'بيانات متاحة':'لا توجد بيانات تحديث',
          icon:Icons.system_update,
        ),
        const SizedBox(height:12),
        const Text('هذه الشاشة للقراءة فقط؛ نشر تحديث جديد يبقى عبر مسار الإصدار المعتمد.',style:TextStyle(color:Colors.blueGrey)),
      ]);
    },
  );

  Widget systemPage()=>ListView(padding:const EdgeInsets.all(12),children:[
    RecordCard(title:'Firebase Authentication',sub:'المشروع: '+projectId+'\n'+(FirebaseAuth.instance.currentUser?.email??'—'),status:'متصل',icon:Icons.verified_user),
    const SizedBox(height:8),RecordCard(title:'Cloud Firestore',sub:'المحلات: '+shops.length.toString()+' · الحسابات: '+profiles.length.toString()+' · الحجوزات: '+reservations.length.toString(),status:'متصل',icon:Icons.storage),
    const SizedBox(height:8),RecordCard(title:'التطبيق',sub:'BARBERLY Owner · 2.3.0\nFlutter Native — لا يستخدم WebView.',status:'أصلي',icon:Icons.phone_android),
    const SizedBox(height:14),FilledButton.icon(onPressed:refresh,icon:const Icon(Icons.sync),label:const Text('مزامنة البيانات')),
  ]);
  Widget cardList(List<Widget> items)=>ListView.separated(padding:const EdgeInsets.all(12),itemCount:items.length,separatorBuilder:(_,__)=>const SizedBox(height:9),itemBuilder:(c,i)=>items[i]);
}

class StatCard extends StatelessWidget{
  const StatCard(this.title,this.value,this.icon,{super.key});
  final String title,value;final IconData icon;
  @override Widget build(BuildContext context)=>Container(padding:const EdgeInsets.all(13),
    decoration:BoxDecoration(color:Colors.white,border:Border.all(color:const Color(0xFFE1E9E3)),borderRadius:BorderRadius.circular(17)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
      Icon(icon,color:forest),Text(value,style:const TextStyle(fontSize:25,fontWeight:FontWeight.w900)),
      Text(title,style:const TextStyle(fontSize:12,color:Colors.blueGrey,fontWeight:FontWeight.w700))]));
}
class RecordCard extends StatelessWidget{
  const RecordCard({super.key,required this.title,required this.sub,required this.status,required this.icon,this.actions=const[]});
  final String title,sub,status;final IconData icon;final List<Widget> actions;
  @override Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(13),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Row(children:[CircleAvatar(backgroundColor:const Color(0xFFEAF5D9),child:Icon(icon,color:forest)),const SizedBox(width:10),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(fontWeight:FontWeight.w900)),
        Text(status,style:const TextStyle(color:Colors.blueGrey,fontSize:12))]))]),
    const SizedBox(height:9),Text(sub,style:const TextStyle(color:Colors.blueGrey,fontSize:12,height:1.5)),
    if(actions.isNotEmpty)...[const SizedBox(height:10),Wrap(spacing:6,runSpacing:6,children:actions)],
  ])));
}
class ActionButton extends StatelessWidget{
  const ActionButton(this.title,this.icon,this.tap,{super.key,this.danger=false});
  final String title;final IconData icon;final VoidCallback tap;final bool danger;
  @override Widget build(BuildContext context)=>OutlinedButton.icon(onPressed:tap,icon:Icon(icon,size:16),label:Text(title),
    style:OutlinedButton.styleFrom(foregroundColor:danger?Colors.red.shade700:forest,side:BorderSide(color:danger?Colors.red.shade200:const Color(0xFFE1E9E3)),
      padding:const EdgeInsets.symmetric(horizontal:10,vertical:8),minimumSize:const Size(0,38),textStyle:const TextStyle(fontSize:12,fontWeight:FontWeight.w800)));
}
String statusLabel(String s)=>({'open':'مفتوح','closed':'مغلق','waiting':'في الانتظار','called':'تم النداء','serving':'قيد الخدمة','completed':'مكتمل','cancelled':'ملغى','skipped':'لم يحضر','trial':'تجريبي','active':'نشط','expired':'منتهٍ','monthly':'شهري','yearly':'سنوي','free':'مجاني','deleted':'محذوف','suspended':'معلّق'}[s]??s);
String dateValue(dynamic v)=>v is Timestamp?v.toDate().toIso8601String().substring(0,10):'—';
).hasMatch(phone.text.trim()))throw Exception('الاسم أو رقم الهاتف غير صالح.');
    final db=FirebaseFirestore.instance,id=p['id'] as String,actor=FirebaseAuth.instance.currentUser!.uid;
    if(id==actor)throw Exception('لا يمكن تعديل حساب المالك.');
    await db.runTransaction((tx)async{
      final ref=db.collection('profiles').doc(id),snap=await tx.get(ref);
      if(!snap.exists)throw Exception('الحساب غير موجود.');
      final before=snap.data()!;
      final after={'displayName':name.text.trim(),'phoneNumber':phone.text.trim()};
      tx.update(ref,{...after,'updatedAt':FieldValue.serverTimestamp()});
      final log=db.collection('adminAuditLogs').doc();
      tx.set(log,{'action':'account.profile.update','targetType':'account','targetId':id,'actorUid':actor,'createdAt':FieldValue.serverTimestamp(),
        'before':{'displayName':before['displayName'],'phoneNumber':before['phoneNumber']},'after':after});
    });
    message('تم تحديث الحساب.');await refresh();
  }

  Future<void> editSubscription(Map<String,dynamic> s) async {
    var plan=(s['plan']??'free').toString();
    var status=(s['subscriptionStatus']??'expired').toString();
    var trialEnd=s['trialEndsAt'] is Timestamp?(s['trialEndsAt'] as Timestamp).toDate():DateTime.now().add(const Duration(days:14));
    var subEnd=s['subscriptionEndsAt'] is Timestamp?(s['subscriptionEndsAt'] as Timestamp).toDate():DateTime.now().add(const Duration(days:30));
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setLocal)=>AlertDialog(
      title:const Text('إدارة الاشتراك'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        DropdownButtonFormField<String>(value:plan,decoration:const InputDecoration(labelText:'الخطة'),
          items:const [DropdownMenuItem(value:'free',child:Text('مجاني')),DropdownMenuItem(value:'monthly',child:Text('شهري')),DropdownMenuItem(value:'yearly',child:Text('سنوي'))],
          onChanged:(v){if(v!=null)setLocal(()=>plan=v);}),
        const SizedBox(height:10),
        DropdownButtonFormField<String>(value:status,decoration:const InputDecoration(labelText:'الحالة'),
          items:const [DropdownMenuItem(value:'trial',child:Text('تجريبي')),DropdownMenuItem(value:'active',child:Text('نشط')),DropdownMenuItem(value:'expired',child:Text('منتهٍ')),DropdownMenuItem(value:'cancelled',child:Text('ملغى'))],
          onChanged:(v){if(v!=null)setLocal(()=>status=v);}),
        if(status=='trial')TextButton.icon(onPressed:()async{
          final d=await showDatePicker(context:ctx,initialDate:trialEnd.isBefore(DateTime.now())?DateTime.now():trialEnd,
            firstDate:DateTime.now(),lastDate:DateTime.now().add(const Duration(days:365)));
          if(d!=null)setLocal(()=>trialEnd=d);
        },icon:const Icon(Icons.event),label:Text('نهاية التجربة: '+dateOnly(trialEnd))),
        if(status=='active')TextButton.icon(onPressed:()async{
          final d=await showDatePicker(context:ctx,initialDate:subEnd.isBefore(DateTime.now())?DateTime.now():subEnd,
            firstDate:DateTime.now(),lastDate:DateTime.now().add(const Duration(days:1460)));
          if(d!=null)setLocal(()=>subEnd=d);
        },icon:const Icon(Icons.event),label:Text('نهاية الاشتراك: '+dateOnly(subEnd))),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('حفظ'))],
    )));
    if(ok!=true)return;
    if(status=='active'&&plan=='free')throw Exception('اختر الخطة الشهرية أو السنوية لتفعيل الاشتراك.');
    if(status=='trial'&&!trialEnd.isAfter(DateTime.now()))throw Exception('نهاية التجربة يجب أن تكون في المستقبل.');
    if(status=='active'&&!subEnd.isAfter(DateTime.now()))throw Exception('نهاية الاشتراك يجب أن تكون في المستقبل.');
    final db=FirebaseFirestore.instance,id=s['id'] as String,actor=FirebaseAuth.instance.currentUser!.uid;
    await db.runTransaction((tx)async{
      final ref=db.collection('shops').doc(id),snap=await tx.get(ref);
      if(!snap.exists)throw Exception('المحل غير موجود.');
      final before=snap.data()!;
      final after=<String,dynamic>{
        'plan':plan,'subscriptionStatus':status,
        'trialEndsAt':status=='trial'?Timestamp.fromDate(trialEnd):null,
        'subscriptionEndsAt':status=='active'?Timestamp.fromDate(subEnd):null,
      };
      tx.update(ref,{...after,'updatedAt':FieldValue.serverTimestamp(),'updatedBy':actor});
      final log=db.collection('adminAuditLogs').doc();
      tx.set(log,{'action':'subscription.update','targetType':'shop','targetId':id,'actorUid':actor,'createdAt':FieldValue.serverTimestamp(),
        'before':{'plan':before['plan'],'subscriptionStatus':before['subscriptionStatus'],'trialEndsAt':before['trialEndsAt'],'subscriptionEndsAt':before['subscriptionEndsAt']},'after':after});
    });
    message('تم تحديث الاشتراك.');await refresh();
  }

  @override
  Widget build(BuildContext context) {
    final wide=MediaQuery.sizeOf(context).width>=820;
    return Directionality(textDirection:TextDirection.rtl,child:Scaffold(
      appBar:AppBar(title:Text('BARBERLY · '+titles[tab]),actions:[
        IconButton(tooltip:'تحديث',onPressed:loading?null:refresh,icon:const Icon(Icons.refresh)),
        IconButton(tooltip:'خروج',onPressed:()=>FirebaseAuth.instance.signOut(),icon:const Icon(Icons.logout)),
      ]),
      body:Row(children:[
        if(wide)NavigationRail(backgroundColor:Colors.white,selectedIndex:tab,labelType:NavigationRailLabelType.all,
          onDestinationSelected:(i)=>setState(()=>tab=i),
          destinations:[for(var i=0;i<titles.length;i++)NavigationRailDestination(icon:Icon(icons[i]),label:Text(titles[i]))]),
        Expanded(child:Column(children:[
          if(!wide)SizedBox(height:68,child:ListView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.all(8),
            children:[for(var i=0;i<titles.length;i++)Padding(padding:const EdgeInsets.symmetric(horizontal:4),child:ChoiceChip(
              selected:tab==i,label:Text(titles[i]),avatar:Icon(icons[i],size:17),onSelected:(_)=>setState(()=>tab=i)))])),
          if(tab>=1&&tab<=4)Padding(padding:const EdgeInsets.all(10),child:TextField(
            onChanged:(v)=>setState(()=>search=v),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'بحث بالاسم أو الهاتف أو المعرّف'))),
          Expanded(child:loading?const Center(child:CircularProgressIndicator()):error!=null
            ?Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
              Text(error!,textAlign:TextAlign.center),const SizedBox(height:14),FilledButton(onPressed:refresh,child:const Text('إعادة المحاولة'))])))
            :page()),
        ])),
      ]),
    ));
  }
  Widget page(){
    switch(tab){case 0:return overview();case 1:return shopPage();case 2:return accountPage();case 3:return reservationPage();case 4:return subscriptionPage();case 5:return auditPage();default:return systemPage();}
  }
  Widget overview(){
    final liveShops=shops.where((s)=>(s['platformStatus']??'active')!='deleted').length;
    final liveProfiles=profiles.where((p)=>(p['platformStatus']??'active')=='active').length;
    final queue=reservations.where((r)=>['waiting','called','serving'].contains(r['status'])).length;
    return ListView(padding:const EdgeInsets.all(14),children:[
      Container(padding:const EdgeInsets.all(22),decoration:BoxDecoration(color:forest,borderRadius:BorderRadius.circular(22)),
        child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('مرحباً بك في مركز الإدارة',style:TextStyle(color:Colors.white,fontSize:20,fontWeight:FontWeight.w900)),
          SizedBox(height:8),Text('إدارة منصة BARBERLY من تطبيق Flutter أصلي.',style:TextStyle(color:Colors.white70))])),
      const SizedBox(height:14),
      GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:MediaQuery.sizeOf(context).width>600?4:2,
        crossAxisSpacing:9,mainAxisSpacing:9,childAspectRatio:1.5,children:[
          StatCard('المحلات النشطة',liveShops.toString(),Icons.store),
          StatCard('الحسابات النشطة',liveProfiles.toString(),Icons.people),
          StatCard('الطابور الحالي',queue.toString(),Icons.groups),
          StatCard('الحجوزات الكلية',reservations.length.toString(),Icons.calendar_month),
        ]),
      const SizedBox(height:16),const Text('اختصارات الإدارة',style:TextStyle(fontWeight:FontWeight.w900,fontSize:17)),
      for(final item in [(1,'إدارة المحلات',Icons.store),(2,'إدارة الحسابات',Icons.people),(3,'متابعة الحجوزات',Icons.calendar_month),(5,'سجل العمليات',Icons.receipt_long)])
        Card(child:ListTile(onTap:()=>setState(()=>tab=item.$1),leading:Icon(item.$3,color:forest),title:Text(item.$2,style:const TextStyle(fontWeight:FontWeight.w800)),trailing:const Icon(Icons.chevron_left))),
    ]);
  }
  Widget shopPage()=>cardList(filtered(shops).map((s){
    final deleted=s['platformStatus']=='deleted';
    final active=reservations.where((r)=>r['shopId']==s['id']&&['waiting','called','serving'].contains(r['status'])).length;
    return RecordCard(title:(s['name']??'محل بلا اسم').toString(),sub:(s['city']??'—').toString()+' · '+(s['phone']??'—').toString()+'\nID: '+s['id'].toString(),
      status:deleted?'محذوف':(s['status']??'مغلق').toString(),icon:Icons.store,actions:[
        ActionButton('تعديل',Icons.edit,()=>editShop(s)),
        ActionButton('حذف',Icons.delete,()=>confirm('حذف المحل','سيُخفى المحل مع الاحتفاظ بسجلاته. الحجوزات النشطة: '+active.toString(),()=>shopArchive(s,true)),danger:true),
        if(deleted)ActionButton('استعادة',Icons.restore,()=>confirm('استعادة المحل','سيبقى مغلقاً حتى تفتحه.',()=>shopArchive(s,false))),
      ]);
  }).toList());
  Widget accountPage()=>cardList(filtered(profiles).map((p){
    final id=p['id'].toString(), self=id==FirebaseAuth.instance.currentUser?.uid;
    final status=(p['platformStatus']??'active').toString(), deleted=status=='deleted', suspended=status=='suspended';
    return RecordCard(title:(p['displayName']??'حساب').toString(),sub:(p['role']??'—').toString()+' · '+(p['phoneNumber']??'—').toString()+'\nUID: '+id,
      status:deleted?'محذوف':suspended?'معلّق':'نشط',icon:Icons.person,actions:self?[]:[
        ActionButton('تعديل',Icons.edit,()=>editAccount(p)),
        ActionButton('تعليق',Icons.pause,()=>confirm('تعليق الحساب','سيُمنع من خدمات BARBERLY دون تعطيل Firebase.',()=>accountStatus(p,'suspended')),danger:true),
        ActionButton('تفعيل',Icons.check_circle,()=>confirm('تفعيل الحساب','إعادة السماح باستخدام المنصة؟',()=>accountStatus(p,'active'))),
        ActionButton('حذف',Icons.delete,()=>confirm('حذف الحساب','حذف داخل BARBERLY فقط دون حذف مستخدم Firebase.',()=>accountStatus(p,'deleted')),danger:true),
        if(deleted)ActionButton('استعادة',Icons.restore,()=>confirm('استعادة الحساب','إعادة الحساب إلى المنصة؟',()=>accountStatus(p,'active'))),
      ]);
  }).toList());
  Widget reservationPage()=>cardList(filtered(reservations).map((r){
    final status=(r['status']??'').toString();
    final options=switch(status){'waiting'=>['called','cancelled','skipped'],'called'=>['serving','cancelled','skipped'],'serving'=>['completed'],_=> <String>[]};
    return RecordCard(title:(r['customerName']??r['displayName']??'زبون').toString()+' · #'+(r['queueNumber']??'—').toString(),
      sub:(r['shopName']??'').toString()+' · '+(r['customerPhone']??r['phoneNumber']??'—').toString()+'\n'+r['id'].toString(),
      status:statusLabel(status),icon:Icons.confirmation_number,
      actions:[for(final next in options)ActionButton(statusLabel(next),Icons.sync,()=>confirm('تغيير حالة الحجز','تغيير الحالة إلى '+statusLabel(next)+'؟',()=>reservationTransition(r,next)))]);
  }).toList());
  Widget subscriptionPage()=>cardList(filtered(shops).map((s)=>RecordCard(
    title:(s['name']??'محل').toString(),sub:'الخطة: '+statusLabel((s['plan']??'—').toString())+' · نهاية الاشتراك: '+dateValue(s['subscriptionEndsAt']??s['trialEndsAt']),
    status:statusLabel((s['subscriptionStatus']??'غير محدد').toString()),icon:Icons.card_membership,
    actions:[ActionButton('إدارة الاشتراك',Icons.edit_calendar,()=>editSubscription(s))],
  )).toList());
  Widget auditPage()=>ListView.separated(padding:const EdgeInsets.all(12),itemCount:logs.length,separatorBuilder:(_,__)=>const SizedBox(height:7),
    itemBuilder:(c,i){final l=logs[i];return Card(child:ListTile(leading:const Icon(Icons.history,color:forest),
      title:Text((l['action']??'عملية').toString(),style:const TextStyle(fontWeight:FontWeight.w800)),
      subtitle:Text((l['targetType']??'').toString()+' · '+(l['targetId']??'').toString()+'\n'+dateValue(l['createdAt'])),isThreeLine:true));});
  Widget systemPage()=>ListView(padding:const EdgeInsets.all(12),children:[
    RecordCard(title:'Firebase Authentication',sub:'المشروع: '+projectId+'\n'+(FirebaseAuth.instance.currentUser?.email??'—'),status:'متصل',icon:Icons.verified_user),
    const SizedBox(height:8),RecordCard(title:'Cloud Firestore',sub:'المحلات: '+shops.length.toString()+' · الحسابات: '+profiles.length.toString()+' · الحجوزات: '+reservations.length.toString(),status:'متصل',icon:Icons.storage),
    const SizedBox(height:8),RecordCard(title:'التطبيق',sub:'BARBERLY Owner · 2.3.0\nFlutter Native — لا يستخدم WebView.',status:'أصلي',icon:Icons.phone_android),
    const SizedBox(height:14),FilledButton.icon(onPressed:refresh,icon:const Icon(Icons.sync),label:const Text('مزامنة البيانات')),
  ]);
  Widget cardList(List<Widget> items)=>ListView.separated(padding:const EdgeInsets.all(12),itemCount:items.length,separatorBuilder:(_,__)=>const SizedBox(height:9),itemBuilder:(c,i)=>items[i]);
}

class StatCard extends StatelessWidget{
  const StatCard(this.title,this.value,this.icon,{super.key});
  final String title,value;final IconData icon;
  @override Widget build(BuildContext context)=>Container(padding:const EdgeInsets.all(13),
    decoration:BoxDecoration(color:Colors.white,border:Border.all(color:const Color(0xFFE1E9E3)),borderRadius:BorderRadius.circular(17)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
      Icon(icon,color:forest),Text(value,style:const TextStyle(fontSize:25,fontWeight:FontWeight.w900)),
      Text(title,style:const TextStyle(fontSize:12,color:Colors.blueGrey,fontWeight:FontWeight.w700))]));
}
class RecordCard extends StatelessWidget{
  const RecordCard({super.key,required this.title,required this.sub,required this.status,required this.icon,this.actions=const[]});
  final String title,sub,status;final IconData icon;final List<Widget> actions;
  @override Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(13),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Row(children:[CircleAvatar(backgroundColor:const Color(0xFFEAF5D9),child:Icon(icon,color:forest)),const SizedBox(width:10),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(fontWeight:FontWeight.w900)),
        Text(status,style:const TextStyle(color:Colors.blueGrey,fontSize:12))]))]),
    const SizedBox(height:9),Text(sub,style:const TextStyle(color:Colors.blueGrey,fontSize:12,height:1.5)),
    if(actions.isNotEmpty)...[const SizedBox(height:10),Wrap(spacing:6,runSpacing:6,children:actions)],
  ])));
}
class ActionButton extends StatelessWidget{
  const ActionButton(this.title,this.icon,this.tap,{super.key,this.danger=false});
  final String title;final IconData icon;final VoidCallback tap;final bool danger;
  @override Widget build(BuildContext context)=>OutlinedButton.icon(onPressed:tap,icon:Icon(icon,size:16),label:Text(title),
    style:OutlinedButton.styleFrom(foregroundColor:danger?Colors.red.shade700:forest,side:BorderSide(color:danger?Colors.red.shade200:const Color(0xFFE1E9E3)),
      padding:const EdgeInsets.symmetric(horizontal:10,vertical:8),minimumSize:const Size(0,38),textStyle:const TextStyle(fontSize:12,fontWeight:FontWeight.w800)));
}
String statusLabel(String s)=>({'open':'مفتوح','closed':'مغلق','waiting':'في الانتظار','called':'تم النداء','serving':'قيد الخدمة','completed':'مكتمل','cancelled':'ملغى','skipped':'لم يحضر','trial':'تجريبي','active':'نشط','expired':'منتهٍ','monthly':'شهري','yearly':'سنوي','free':'مجاني','deleted':'محذوف','suspended':'معلّق'}[s]??s);
String dateValue(dynamic v)=>v is Timestamp?v.toDate().toIso8601String().substring(0,10):'—';
