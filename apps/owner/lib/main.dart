import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:barberly_core/app_update.dart';

const projectId = 'barberly-1f089';
const forest = Color(0xFF173D35);
const lime = Color(0xFFC6F36B);
const canvas = Color(0xFFF3F6F3);

DateTime _endOfSelectedDay(DateTime date) =>
    DateTime(date.year, date.month, date.day, 23, 59, 59, 999);

const _ownerThemePreferenceKey = 'barberly_owner_theme_mode_v1';
final ValueNotifier<ThemeMode> _ownerThemeMode = ValueNotifier<ThemeMode>(ThemeMode.dark);

Future<void> _loadOwnerTheme() async {
  try {
    final preferences = await SharedPreferences.getInstance();
    final savedMode = preferences.getString(_ownerThemePreferenceKey) ?? 'dark';
    _ownerThemeMode.value = savedMode == 'dark'
        ? ThemeMode.dark
        : ThemeMode.light;
  } catch (_) {
    _ownerThemeMode.value = ThemeMode.dark;
  }
}

Future<void> _toggleOwnerTheme() async {
  final next = _ownerThemeMode.value == ThemeMode.dark
      ? ThemeMode.light
      : ThemeMode.dark;
  _ownerThemeMode.value = next;
  try {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _ownerThemePreferenceKey,
      next == ThemeMode.dark ? 'dark' : 'light',
    );
  } catch (_) {
    // The selected theme remains active for the current session.
  }
}

Widget _ownerThemeAction() => ValueListenableBuilder<ThemeMode>(
  valueListenable: _ownerThemeMode,
  builder: (context, mode, _) => IconButton(
    tooltip: mode == ThemeMode.dark
        ? 'التبديل إلى الوضع النهاري'
        : 'التبديل إلى الوضع الليلي',
    onPressed: _toggleOwnerTheme,
    icon: Icon(mode == ThemeMode.dark
        ? Icons.light_mode_rounded
        : Icons.dark_mode_rounded),
  ),
);

ThemeData ownerTheme({bool dark = false}) {
  final background = dark ? const Color(0xFF0B0B0D) : canvas;
  final surface = dark ? const Color(0xFF191919) : Colors.white;
  final foreground = dark ? const Color(0xFFF4F1EB) : const Color(0xFF14211F);
  final muted = dark ? const Color(0xFFB9B0A4) : const Color(0xFF73817C);
  final line = dark ? const Color(0xFF3A332C) : const Color(0xFFE1E9E3);
  final primary = dark ? const Color(0xFFFFB547) : forest;
  return ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    colorScheme: ColorScheme.fromSeed(
      seedColor: dark ? const Color(0xFF342419) : forest,
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: primary,
      secondary: dark ? const Color(0xFFFFD166) : lime,
      surface: surface,
    ),
    scaffoldBackgroundColor: background,
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      foregroundColor: foreground,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      labelStyle: TextStyle(color: muted),
      prefixIconColor: muted,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: line),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: surface,
      selectedIconTheme: IconThemeData(color: primary),
      unselectedIconTheme: IconThemeData(color: muted),
      selectedLabelTextStyle: TextStyle(color: primary, fontWeight: FontWeight.w800),
      unselectedLabelTextStyle: TextStyle(color: muted),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? const Color(0xFF29382F) : const Color(0xFF14211F),
      contentTextStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _loadOwnerTheme();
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
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
    valueListenable: _ownerThemeMode,
    builder: (context, mode, _) => MaterialApp(
      title: 'BARBERLY — المالك',
      debugShowCheckedModeBanner: false,
      theme: ownerTheme(),
      darkTheme: ownerTheme(dark: true),
      themeMode: mode,
      home: startupError == null
          ? const AuthGate()
          : Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'تعذر تشغيل Firebase\\n$startupError',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
    ),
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
      Align(alignment: AlignmentDirectional.centerEnd, child: _ownerThemeAction()),
      Container(
        height: 82,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          boxShadow: [
            BoxShadow(
              color: Theme.of(context).colorScheme.primary.withValues(alpha: .10),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Icon(
          Icons.content_cut_rounded,
          color: Theme.of(context).colorScheme.primary,
          size: 40,
        ),
      ),
      const SizedBox(height: 22),
      Text(
        'BARBERLY',
        style: Theme.of(context).textTheme.headlineMedium?.copyWith(
          fontSize: 30,
          fontWeight: FontWeight.w900,
          letterSpacing: 2,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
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
      // Keep Firestore reads bounded while avoiding one network round-trip per shop.
      for (var offset = 0; offset < s.length; offset += 5) {
        final batch = s.skip(offset).take(5).toList();
        final reservationGroups = await Future.wait(batch.map((shop) async {
          final docs = await db
              .collection('shops')
              .doc(shop['id'])
              .collection('reservations')
              .get();
          return docs.docs.map((d) => {
            'id': d.id,
            'shopId': shop['id'],
            'shopName': shop['name'] ?? '—',
            ...d.data(),
          }).toList();
        }));
        q.addAll(reservationGroups.expand((group) => group));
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
  String dateOnly(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  String subscriptionStartDate(Map<String, dynamic> shop) {
    if (shop['subscriptionStatus'] == 'trial') {
      return dateValue(shop['trialStartedAt']);
    }
    if (shop['subscriptionStatus'] != 'active') return '—';
    final activations = logs.where((entry) {
      if (entry['action'] != 'subscription.update' ||
          entry['targetId'] != shop['id']) {
        return false;
      }
      final before = entry['before'];
      final after = entry['after'];
      if (before is! Map || after is! Map) return false;
      return before['subscriptionStatus'] != 'active' &&
          after['subscriptionStatus'] == 'active';
    }).toList();
    // Audit entries are loaded newest first; the first transition is the latest activation.
    return activations.isEmpty ? 'غير مسجل في سجل التفعيل' : dateValue(activations.first['createdAt']);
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
      final before=snap.data()??{}, status=archive?'deleted':'active';      tx.update(ref,{'platformStatus':status,'status':'closed','updatedAt':FieldValue.serverTimestamp(),'updatedBy':actor});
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
      tx.set(log,{'action':'reservation.transition','targetType':'reservation','targetId':'$shopId/$id','actorUid':actor,'createdAt':FieldValue.serverTimestamp(),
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

  Future<void> showShopDetails(Map<String, dynamic> shop) async {
    final shopId = shop['id'].toString();
    final ownerUid = shop['ownerId']?.toString();
    final barberMatches = profiles.where((profile) =>
        profile['id'] == ownerUid && profile['role'] == 'barber').toList();
    final barber = barberMatches.isEmpty ? null : barberMatches.first;
    final rawEnd = shop['subscriptionStatus'] == 'trial'
        ? shop['trialEndsAt']
        : shop['subscriptionEndsAt'];
    final endDate = rawEnd is Timestamp ? dateOnly(rawEnd.toDate()) : 'غير محدد';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text((shop['name'] ?? 'ملف المحل').toString()),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _detailLine('معرّف المحل', shopId),
                _detailLine('المدينة', shop['city']),
                _detailLine('الهاتف', shop['phone']),
                _detailLine('حالة التشغيل', statusLabel((shop['status'] ?? 'closed').toString())),
                _detailLine('حالة المنصة', statusLabel((shop['platformStatus'] ?? 'active').toString())),
                _detailLine('الخطة', statusLabel((shop['plan'] ?? 'free').toString())),
                _detailLine('الاشتراك', statusLabel((shop['subscriptionStatus'] ?? 'غير محدد').toString())),
                _detailLine('بداية الاشتراك/التجربة', subscriptionStartDate(shop)),
                _detailLine('نهاية الصلاحية', endDate),
                _detailLine('متوسط الخدمة', '${shop['averageServiceMinutes'] ?? 20} دقيقة'),
                _detailLine('سعة الطابور', shop['queueCapacity'] ?? 25),
                const Divider(height: 24),
                Text('ملف الحلاق المرتبط', style: Theme.of(dialogContext).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (barber == null)
                  const Text('لم يُعثر على حساب حلاق مرتبط بهذا المحل ضمن البيانات المحمّلة.')
                else ...[
                  _detailLine('الاسم', barber['displayName']),
                  _detailLine('الدور', barber['role']),
                  _detailLine('الهاتف', barber['phoneNumber']),
                  _detailLine('البريد', barber['email']),
                  _detailLine('حالة الحساب', statusLabel((barber['platformStatus'] ?? 'active').toString())),
                  _detailLine('UID', barber['id']),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق')),
          if ((shop['platformStatus'] ?? 'active') != 'deleted')
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(dialogContext);
                editSubscription(shop);
              },
              icon: const Icon(Icons.card_membership),
              label: const Text('إدارة الاشتراك'),
            ),
        ],
      ),
    );
  }

  Future<void> showAccountDetails(Map<String, dynamic> profile) async {
    final shopId = profile['shopId']?.toString();
    final matchingShops = shops.where((shop) => shop['id'] == shopId).toList();
    final shop = matchingShops.isEmpty ? null : matchingShops.first;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text((profile['displayName'] ?? 'ملف الحساب').toString()),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _detailLine('UID', profile['id']),
                _detailLine('الدور', profile['role']),
                _detailLine('الهاتف', profile['phoneNumber']),
                _detailLine('البريد', profile['email']),
                _detailLine('حالة الحساب', statusLabel((profile['platformStatus'] ?? 'active').toString())),
                _detailLine('معرّف المحل', shopId),
                _detailLine('المحل المرتبط', shop?['name'] ?? 'لا يوجد ارتباط مسجل'),
                _detailLine('تاريخ الإنشاء', dateValue(profile['createdAt'])),
                _detailLine('آخر تحديث', dateValue(profile['updatedAt'])),
              ],
            ),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق'))],
      ),
    );
  }

  Widget _detailLine(String label, dynamic value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 132, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800))),
        const SizedBox(width: 8),
        Expanded(child: SelectableText((value == null || value.toString().isEmpty) ? '—' : value.toString())),
      ],
    ),
  );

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
    final normalizedPhone=phone.text.trim();
    if(name.text.trim().length<2||!normalizedPhone.startsWith('+213')||normalizedPhone.length!=13||!RegExp(r'^\+213[0-9]{9}$').hasMatch(normalizedPhone)) {
      throw Exception('الاسم أو رقم الهاتف غير صالح.');
    }
    final db=FirebaseFirestore.instance,id=p['id'] as String,actor=FirebaseAuth.instance.currentUser!.uid;
    if(id==actor)throw Exception('لا يمكن تعديل حساب المالك.');
    await db.runTransaction((tx)async{
      final ref=db.collection('profiles').doc(id),snap=await tx.get(ref);
      if(!snap.exists)throw Exception('الحساب غير موجود.');
      final before=snap.data()!;
      final after={'displayName':name.text.trim(),'phoneNumber':normalizedPhone};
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
        DropdownButtonFormField<String>(initialValue:plan,decoration:const InputDecoration(labelText:'الخطة'),
          items:const [DropdownMenuItem(value:'free',child:Text('مجاني')),DropdownMenuItem(value:'monthly',child:Text('شهري')),DropdownMenuItem(value:'yearly',child:Text('سنوي'))],
          onChanged:(v){if(v!=null)setLocal(()=>plan=v);}),
        const SizedBox(height:10),
        DropdownButtonFormField<String>(initialValue:status,decoration:const InputDecoration(labelText:'الحالة'),
          items:const [DropdownMenuItem(value:'trial',child:Text('تجريبي')),DropdownMenuItem(value:'active',child:Text('نشط')),DropdownMenuItem(value:'expired',child:Text('منتهٍ')),DropdownMenuItem(value:'cancelled',child:Text('ملغى'))],
          onChanged:(v){if(v!=null)setLocal(()=>status=v);}),
        if(status=='trial')TextButton.icon(onPressed:()async{
          final d=await showDatePicker(context:ctx,initialDate:trialEnd.isBefore(DateTime.now())?DateTime.now():trialEnd,
            firstDate:DateTime.now(),lastDate:DateTime.now().add(const Duration(days:365)));
          if(d!=null)setLocal(()=>trialEnd=_endOfSelectedDay(d));
        },icon:const Icon(Icons.event),label:Text('نهاية التجربة: ${dateOnly(trialEnd)}')),
        if(status=='active')TextButton.icon(onPressed:()async{
          final d=await showDatePicker(context:ctx,initialDate:subEnd.isBefore(DateTime.now())?DateTime.now():subEnd,
            firstDate:DateTime.now(),lastDate:DateTime.now().add(const Duration(days:1460)));
          if(d!=null)setLocal(()=>subEnd=_endOfSelectedDay(d));
        },icon:const Icon(Icons.event),label:Text('نهاية الاشتراك: ${dateOnly(subEnd)}')),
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
      final activationTime = Timestamp.fromDate(DateTime.now());
      final existingTrialStart = before['trialStartedAt'];
      final after=<String,dynamic>{
        'plan':plan,
        'subscriptionStatus':status,
        'trialStartedAt':status == 'trial'
            ? (before['subscriptionStatus'] == 'trial' && existingTrialStart is Timestamp
                ? existingTrialStart
                : activationTime)
            : existingTrialStart,
        'trialEndsAt':status=='trial'?Timestamp.fromDate(trialEnd):null,
        'subscriptionEndsAt':status=='active'?Timestamp.fromDate(subEnd):null,
      };
      tx.update(ref,{...after,'updatedAt':FieldValue.serverTimestamp(),'updatedBy':actor});
      final log=db.collection('adminAuditLogs').doc();
      tx.set(log,{'action':'subscription.update','targetType':'shop','targetId':id,'actorUid':actor,'createdAt':FieldValue.serverTimestamp(),
        'before':{
          'plan':before['plan'],
          'subscriptionStatus':before['subscriptionStatus'],
          'trialStartedAt':before['trialStartedAt'],
          'trialEndsAt':before['trialEndsAt'],
          'subscriptionEndsAt':before['subscriptionEndsAt'],
        },
        'after':after});
    });
    message('تم تحديث الاشتراك.');await refresh();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return PopScope(
      canPop: tab == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && tab != 0) setState(() => tab = 0);
      },
      child: Directionality(textDirection:TextDirection.rtl,child:Scaffold(
      appBar:AppBar(title:Text('BARBERLY · ${titles[tab]}'),actions:[
        _ownerThemeAction(),
        IconButton(tooltip:'تحديث',onPressed:loading?null:refresh,icon:const Icon(Icons.refresh)),
        IconButton(tooltip:'خروج',onPressed:()=>FirebaseAuth.instance.signOut(),icon:const Icon(Icons.logout)),
      ]),
      body:Row(children:[
        if(wide)NavigationRail(backgroundColor:Theme.of(context).colorScheme.surface,selectedIndex:tab,labelType:NavigationRailLabelType.all,
          onDestinationSelected:(i)=>setState(()=>tab=i),
          destinations:[for(var i=0;i<titles.length;i++)NavigationRailDestination(icon:Icon(icons[i]),label:Text(titles[i]))]),
        Expanded(child:Column(children:[
          if(!wide)SizedBox(height:68,child:ListView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.all(8),
            children:[for(var i=0;i<titles.length;i++)Padding(padding:const EdgeInsets.symmetric(horizontal:4),child:ChoiceChip(
              selected:tab==i,label:Text(titles[i]),avatar:Icon(icons[i],size:17),onSelected:(_)=>setState(()=>tab=i)))])),
          if(tab>=1&&tab<=5)Padding(padding:const EdgeInsets.all(10),child:TextField(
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
    final activeSubscriptions=shops.where((s)=>s['subscriptionStatus']=='active').length;
    final trialSubscriptions=shops.where((s)=>s['subscriptionStatus']=='trial').length;
    final expiredShops = shops.where((shop) {
      final status = (shop['subscriptionStatus'] ?? '').toString();
      final rawEnd = status == 'trial' ? shop['trialEndsAt'] : shop['subscriptionEndsAt'];
      final end = rawEnd is Timestamp ? rawEnd.toDate() : null;
      return status == 'expired' || (end != null && end.isBefore(DateTime.now()));
    }).toList();
    final expiredSubscriptions = expiredShops.length;
    final suspendedProfiles=profiles.where((p)=>p['platformStatus']=='suspended').length;
    final expiringSoon = shops.where((shop) {
      final status = (shop['subscriptionStatus'] ?? '').toString();
      if (status != 'active' && status != 'trial') return false;
      final rawEnd = status == 'trial' ? shop['trialEndsAt'] : shop['subscriptionEndsAt'];
      final end = rawEnd is Timestamp ? rawEnd.toDate() : null;
      return end != null && !end.isBefore(DateTime.now()) &&
          end.difference(DateTime.now()).inDays <= 7;
    }).toList();
    return ListView(padding:const EdgeInsets.all(14),children:[
      Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: Theme.of(context).brightness == Brightness.dark
                ? const [Color(0xFF302014), Color(0xFF111113)]
                : const [Color(0xFF173D35), Color(0xFF24564A)],
          ),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
            color: Theme.of(context).colorScheme.primary.withValues(alpha: .24),
          ),
          boxShadow: [
            BoxShadow(
              color: Theme.of(context).colorScheme.primary.withValues(alpha: .08),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [            Text(
              'مرحباً بك في BARBERLY',
              style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900),
            ),
            SizedBox(height: 8),
            Text(
              'لوحة قيادة المنصة · تحكّم ومتابعة من مكان واحد',
              style: TextStyle(color: Colors.white70, height: 1.5),
            ),
          ],
        ),
      ),
      const SizedBox(height:14),
      GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: MediaQuery.sizeOf(context).width > 900 ? 4 : 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.45,
        children: [
          StatCard('المحلات النشطة',liveShops.toString(),Icons.store),
          StatCard('الحسابات النشطة',liveProfiles.toString(),Icons.people),
          StatCard('الطابور الحالي',queue.toString(),Icons.groups),
          StatCard('الحجوزات الكلية',reservations.length.toString(),Icons.calendar_month),
          StatCard('اشتراكات نشطة',activeSubscriptions.toString(),Icons.verified_rounded),
          StatCard('فترات تجريبية',trialSubscriptions.toString(),Icons.hourglass_top_rounded),
          StatCard('اشتراكات منتهية',expiredSubscriptions.toString(),Icons.event_busy_rounded),
          StatCard('حسابات معلّقة',suspendedProfiles.toString(),Icons.pause_circle_outline_rounded),
        ],
      ),
      const SizedBox(height:16),
      if (expiredSubscriptions > 0 || suspendedProfiles > 0 || expiringSoon.isNotEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Icon(Icons.warning_amber_rounded, color: Theme.of(context).colorScheme.error),
                  const SizedBox(width: 8),
                  const Text('تحتاج إلى متابعة', style: TextStyle(fontWeight: FontWeight.w900)),
                ]),
                const SizedBox(height: 8),
                if (expiredSubscriptions > 0)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_busy_rounded),
                    title: Text('$expiredSubscriptions اشتراك منتهٍ'),
                    subtitle: const Text('راجع المحلات وأعد التفعيل يدوياً عند الحاجة.'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => setState(() => tab = 4),
                  ),
                if (expiringSoon.isNotEmpty)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.hourglass_bottom_rounded),
                    title: Text('${expiringSoon.length} اشتراكاً ينتهي خلال 7 أيام'),
                    subtitle: Text(expiringSoon.take(3).map((shop) => (shop['name'] ?? 'محل').toString()).join(' · ')),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => setState(() => tab = 4),
                  ),
                if (suspendedProfiles > 0)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.pause_circle_outline_rounded),
                    title: Text('$suspendedProfiles حساباً معلّقاً'),
                    subtitle: const Text('راجع الحسابات المعلّقة قبل إعادة تفعيلها.'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => setState(() => tab = 2),
                  ),
              ],
            ),
          ),
        ),
      const SizedBox(height:16),
      Text('اختصارات الإدارة',style:Theme.of(context).textTheme.titleLarge),
      for(final item in [
        (1,'إدارة المحلات',Icons.store),
        (2,'إدارة الحسابات',Icons.people),
        (3,'متابعة الحجوزات',Icons.calendar_month),
        (4,'الاشتراكات والتجارب',Icons.card_membership),
        (5,'سجل العمليات',Icons.receipt_long),
        (6,'التقارير',Icons.bar_chart),
      ])
        Card(child:ListTile(onTap:()=>setState(()=>tab=item.$1),leading:Icon(item.$3,color:Theme.of(context).colorScheme.primary),title:Text(item.$2,style:const TextStyle(fontWeight:FontWeight.w800)),trailing:const Icon(Icons.chevron_left))),
    ]);
  }
  Widget shopPage()=>cardList(filtered(shops).map((s){
    final deleted=s['platformStatus']=='deleted';
    final active=reservations.where((r)=>r['shopId']==s['id']&&['waiting','called','serving'].contains(r['status'])).length;
    return RecordCard(title:(s['name']??'محل بلا اسم').toString(),sub:"${s['city']??'—'} · ${s['phone']??'—'}\nID: ${s['id']}",
      status:deleted?'محذوف':(s['status']??'مغلق').toString(),icon:Icons.store,actions:[
        ActionButton('ملف المحل',Icons.open_in_new,()=>showShopDetails(s)),
        if(!deleted)ActionButton('تعديل',Icons.edit,()=>editShop(s)),
        if(!deleted)ActionButton((s['status']=='open'?'إغلاق المحل':'فتح المحل'),Icons.store,()=>confirm('تغيير حالة المحل','هل تريد تغيير حالة المحل؟',()=>setShopStatus(s,s['status']=='open'?'closed':'open'))),
        if(!deleted)ActionButton('حذف',Icons.delete,()=>confirm('حذف المحل','سيُخفى المحل مع الاحتفاظ بسجلاته. الحجوزات النشطة: $active',()=>shopArchive(s,true)),danger:true),
        if(deleted)ActionButton('استعادة',Icons.restore,()=>confirm('استعادة المحل','سيبقى مغلقاً حتى تفتحه.',()=>shopArchive(s,false))),
      ]);
  }).toList());
  Widget accountPage()=>cardList(filtered(profiles).map((p){
    final id=p['id'].toString(), self=id==FirebaseAuth.instance.currentUser?.uid;
    final status=(p['platformStatus']??'active').toString(), deleted=status=='deleted', suspended=status=='suspended';
    return RecordCard(title:(p['displayName']??'حساب').toString(),sub:"${p['role']??'—'} · ${p['phoneNumber']??'—'}\nUID: $id",
      status:deleted?'محذوف':suspended?'معلّق':'نشط',icon:Icons.person,actions:[
        ActionButton('ملف الحساب',Icons.badge_outlined,()=>showAccountDetails(p)),
        if(!self&&!deleted)ActionButton('تعديل',Icons.edit,()=>editAccount(p)),
        if(!self&&!deleted&&!suspended)ActionButton('تعليق',Icons.pause,()=>confirm('تعليق الحساب','سيُمنع من خدمات BARBERLY دون تعطيل Firebase.',()=>accountStatus(p,'suspended')),danger:true),
        if(!self&&suspended)ActionButton('تفعيل',Icons.check_circle,()=>confirm('تفعيل الحساب','إعادة السماح باستخدام المنصة؟',()=>accountStatus(p,'active'))),
        if(!self&&!deleted)ActionButton('حذف',Icons.delete,()=>confirm('حذف الحساب','حذف داخل BARBERLY فقط دون حذف مستخدم Firebase.',()=>accountStatus(p,'deleted')),danger:true),
        if(!self&&deleted)ActionButton('استعادة',Icons.restore,()=>confirm('استعادة الحساب','إعادة الحساب إلى المنصة؟',()=>accountStatus(p,'active'))),
      ]);
  }).toList());
  Widget reservationPage()=>cardList(filtered(reservations).map((r){
    final status=(r['status']??'').toString();
    final options=switch(status){'waiting'=>['called','cancelled','skipped'],'called'=>['serving','cancelled','skipped'],'serving'=>['completed'],_=> <String>[]};
    return RecordCard(title:"${r['customerName']??r['displayName']??'زبون'} · #${r['queueNumber']??'—'}",
      sub:"${r['shopName']??''} · ${r['customerPhone']??r['phoneNumber']??'—'}\n${r['id']}",
      status:statusLabel(status),icon:Icons.confirmation_number,
      actions:[for(final next in options)ActionButton(statusLabel(next),Icons.sync,()=>confirm('تغيير حالة الحجز','تغيير الحالة إلى ${statusLabel(next)}؟',()=>reservationTransition(r,next)))]);
  }).toList());
  Widget subscriptionPage()=>cardList(filtered(shops).map((s) {
    final subscriptionStatus=(s['subscriptionStatus']??'غير محدد').toString();
    final rawEnd=s['subscriptionEndsAt']??s['trialEndsAt'];
    final end=rawEnd is Timestamp?rawEnd.toDate():null;
    final daysLeft=end?.difference(DateTime.now()).inDays;
    final managedStatus=subscriptionStatus=='active'||subscriptionStatus=='trial';
    final expiredByDate=managedStatus&&daysLeft!=null&&daysLeft<0;
    final nearExpiry=managedStatus&&daysLeft!=null&&daysLeft>=0&&daysLeft<=7;
    final expiryText=daysLeft==null
        ? 'لا يوجد تاريخ انتهاء محدد'
        : daysLeft<0
            ? 'انتهى منذ ${daysLeft.abs()} يوم'
            : 'متبقي $daysLeft يوم';
    final displayStatus=expiredByDate
        ? 'منتهٍ'
        : nearExpiry
            ? 'قريب الانتهاء'
            : statusLabel(subscriptionStatus);
    return RecordCard(
      title:(s['name']??'محل').toString(),
      sub:"الخطة: ${statusLabel((s['plan']??'—').toString())}\nالبداية: ${subscriptionStartDate(s)} · النهاية: ${dateValue(rawEnd)}\n$expiryText",
      status:displayStatus,
      icon:Icons.card_membership,
      actions:[ActionButton('إدارة الاشتراك',Icons.edit_calendar,()=>editSubscription(s))],
    );
  }).toList());
  Widget auditPage() {
    final visibleLogs = filtered(logs);
    if (visibleLogs.isEmpty) {
      return const Center(child: Text('لا توجد عمليات مطابقة لعبارة البحث.'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: visibleLogs.length,
      separatorBuilder: (_, __) => const SizedBox(height: 7),
      itemBuilder: (context, index) {
        final log = visibleLogs[index];
        return Card(
          child: ExpansionTile(
            leading: const Icon(Icons.history, color: Color(0xFFFFB547)),
            title: Text((log['action'] ?? 'عملية').toString(),
                style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('${log['targetType'] ?? ''} · ${log['targetId'] ?? ''}\n${dateValue(log['createdAt'])}'),
            childrenPadding: const EdgeInsetsDirectional.fromSTEB(18, 0, 18, 14),
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: SelectableText(
                  'المنفّذ: ${log['actorUid'] ?? '—'}\n'
                  'قبل العملية: ${log['before'] ?? '—'}\n'
                  'بعد العملية: ${log['after'] ?? '—'}',
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget reportsPage(){
    final rated=shops.where((s)=>(s['ratingCount'] as num? ?? 0)>0).toList();
    final totalRatings=rated.fold<int>(0,(total,shop)=>total+((shop['ratingCount'] as num?)??0).toInt());
    final totalStars=rated.fold<int>(0,(total,shop)=>total+((shop['ratingTotal'] as num?)??0).toInt());
    final average=totalRatings==0?'—':(totalStars/totalRatings).toStringAsFixed(2);
    final completed=reservations.where((r)=>r['status']=='completed').length;
    final cancelled=reservations.where((r)=>r['status']=='cancelled').length;
    final today = DateTime.now();
    final firstDay = DateTime(today.year, today.month, today.day).subtract(const Duration(days: 6));
    const weekdayNames = ['اثن', 'ثلا', 'أرب', 'خمي', 'جمع', 'سبت', 'أحد'];
    final activity = List.generate(7, (index) {
      final day = firstDay.add(Duration(days: index));
      final count = reservations.where((reservation) {
        final raw = reservation['createdAt'];
        final created = raw is Timestamp ? raw.toDate() : raw is DateTime ? raw : null;
        return created != null && created.year == day.year &&
            created.month == day.month && created.day == day.day;
      }).length;
      return _OwnerChartDay(label: weekdayNames[day.weekday - 1], value: count);
    });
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
      _OwnerActivityChart(days: activity),
      const SizedBox(height:14),
      const Text('تقييمات المحلات',style:TextStyle(fontWeight:FontWeight.w900,fontSize:16)),
      const SizedBox(height:8),
      for(final s in rated)RecordCard(title:(s['name']??'محل').toString(),
        sub:"عدد التقييمات: ${s['ratingCount']??0} · مجموع النجوم: ${s['ratingTotal']??0}",
        status:"${(((s['ratingTotal'] as num?)??0)/((s['ratingCount'] as num?)??1)).toStringAsFixed(1)} / 5",
        icon:Icons.star),
    ]);
  }
  Future<void> _composeAnnouncement() async {
    final titleController = TextEditingController();
    final bodyController = TextEditingController();
    var audience = 'all';
    var sending = false;
    final sent = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('إرسال إعلان إلى التطبيقات'),
          content: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: titleController, maxLength: 90,
                decoration: const InputDecoration(labelText: 'عنوان الإشعار')),
              const SizedBox(height: 8),
              TextField(controller: bodyController, maxLength: 500, minLines: 3, maxLines: 5,
                decoration: const InputDecoration(labelText: 'نص الإشعار')),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: audience,
                decoration: const InputDecoration(labelText: 'الفئة المستهدفة'),
                items: const [
                  DropdownMenuItem(value:'all',child:Text('الحلاقون والزبائن')),
                  DropdownMenuItem(value:'barbers',child:Text('الحلاقون فقط')),
                  DropdownMenuItem(value:'customers',child:Text('الزبائن فقط')),
                ],
                onChanged: sending ? null : (value) {
                  if(value!=null) setDialogState(()=>audience=value);
                },
              ),
            ],
          )),
          actions: [
            TextButton(onPressed:sending?null:()=>Navigator.pop(dialogContext,false),child:const Text('إلغاء')),
            FilledButton.icon(
              onPressed:sending?null:() async {
                final title=titleController.text.trim();
                final body=bodyController.text.trim();
                if(title.length<2||body.length<2) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('أدخل عنواناً ونصاً صالحين.')));
                  return;
                }
                setDialogState(()=>sending=true);
                try {
                  final uid=FirebaseAuth.instance.currentUser?.uid;
                  if(uid==null) throw StateError('انتهت جلسة المالك.');
                  await FirebaseFirestore.instance.collection('platformAnnouncements').add({
                    'title':title,'body':body,'audience':audience,'active':true,
                    'createdAt':FieldValue.serverTimestamp(),'createdBy':uid,
                  });
                  if(dialogContext.mounted) Navigator.pop(dialogContext,true);
                } catch(error) {
                  setDialogState(()=>sending=false);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('تعذر إرسال الإعلان: ${prettyError(error)}')),
                    );
                  }
                }
              },
              icon:sending?const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.send_rounded),
              label:Text(sending?'جارٍ الإرسال...':'إرسال'),
            ),
          ],
        ),
      ),
    );
    titleController.dispose();
    bodyController.dispose();
    if(sent==true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم نشر الإعلان. سيظهر للمستخدمين عند اتصال تطبيقاتهم.')));
    }
  }

  Widget updatesPage()=>ListView(
    padding:const EdgeInsets.all(12),
    children:[
      const Text('مركز تحديثات BARBERLY',style:TextStyle(fontWeight:FontWeight.w900,fontSize:19)),
      const SizedBox(height:6),
      const Text('تحقق من الإصدارات وحمّل التحديثات الآمنة من داخل التطبيق.',style:TextStyle(color:Colors.blueGrey)),
      const SizedBox(height:14),
      const BarberlyUpdateCard(appId:'owner'),
      const SizedBox(height:12),
      FilledButton.icon(onPressed:_composeAnnouncement,icon:const Icon(Icons.campaign_rounded),label:const Text('إرسال إشعار للحلاقين أو الزبائن')),
      const SizedBox(height:14),
      const Text('حالة إصدارات التطبيقات الأخرى',style:TextStyle(fontWeight:FontWeight.w900,fontSize:16)),
      const SizedBox(height:8),
      FutureBuilder<List<DocumentSnapshot<Map<String,dynamic>>>>(
        future:Future.wait([
          FirebaseFirestore.instance.collection('appUpdates').doc('barber').get(),
          FirebaseFirestore.instance.collection('appUpdates').doc('customer').get(),
        ]),
        builder:(ctx,s){
          if(s.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());
          if(s.hasError)return Text('تعذر قراءة بيانات الإصدارات: ${s.error}');
          final docs=s.data??[];
          return Column(children:[
            for(var i=0;i<docs.length;i++)RecordCard(
              title:i==0?'تطبيق الحلاق':'تطبيق الزبون',
              sub:'الإصدار: ${docs[i].data()?['latestVersion']??docs[i].data()?['version']??'غير منشور'}\\nرقم البناء: ${docs[i].data()?['buildNumber']??'—'}',
              status:docs[i].exists?'بيانات متاحة':'لا توجد بيانات تحديث',
              icon:Icons.system_update,
            ),
          ]);
        },
      ),
      const SizedBox(height:12),
      const Text('سيطلب Android تأكيد التثبيت. أما الإعلانات فتصل فور اتصال التطبيق ومزامنته؛ الإرسال الفوري في الخلفية يتطلب خدمة دفع آمنة.',style:TextStyle(color:Colors.blueGrey)),
    ],
  );

  Widget systemPage()=>ListView(padding:const EdgeInsets.all(12),children:[
    RecordCard(title:'Firebase Authentication',sub:'المشروع: $projectId\n${FirebaseAuth.instance.currentUser?.email??'—'}',status:'متصل',icon:Icons.verified_user),
    const SizedBox(height:8),RecordCard(title:'Cloud Firestore',sub:'المحلات: ${shops.length} · الحسابات: ${profiles.length} · الحجوزات: ${reservations.length}',status:'متصل',icon:Icons.storage),
    const SizedBox(height:8),RecordCard(title:'التطبيق',sub:'BARBERLY Owner · 2.3.0\nFlutter Native — لا يستخدم WebView.',status:'أصلي',icon:Icons.phone_android),
    const SizedBox(height:14),FilledButton.icon(onPressed:refresh,icon:const Icon(Icons.sync),label:const Text('مزامنة البيانات')),
  ]);
  Widget cardList(List<Widget> items)=>ListView.separated(padding:const EdgeInsets.all(12),itemCount:items.length,separatorBuilder:(_,__)=>const SizedBox(height:9),itemBuilder:(c,i)=>items[i]);
}

class _OwnerChartDay {
  const _OwnerChartDay({required this.label, required this.value});
  final String label;
  final int value;
}

class _OwnerActivityChart extends StatelessWidget {
  const _OwnerActivityChart({required this.days});
  final List<_OwnerChartDay> days;

  @override
  Widget build(BuildContext context) {
    final peak = days.fold<int>(1, (best, day) => day.value > best ? day.value : best);
    final primary = Theme.of(context).colorScheme.primary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('نشاط الحجوزات — آخر 7 أيام',
                style: TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 14),
            SizedBox(
              height: 126,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final day in days)
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(day.value.toString(),
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Container(
                            height: day.value == 0 ? 4 : 82 * day.value / peak,
                            width: 18,
                            decoration: BoxDecoration(
                              color: primary,
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(day.label, style: const TextStyle(fontSize: 10)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class StatCard extends StatelessWidget{
  const StatCard(this.title,this.value,this.icon,{super.key});
  final String title,value;final IconData icon;
  @override Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(17),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(icon, color: theme.colorScheme.primary),
          Text(value, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
          Text(title, style: theme.textTheme.bodySmall?.copyWith(fontSize: 12, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
class RecordCard extends StatelessWidget{
  const RecordCard({super.key,required this.title,required this.sub,required this.status,required this.icon,this.actions=const[]});
  final String title,sub,status;final IconData icon;final List<Widget> actions;
  @override Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: theme.colorScheme.secondaryContainer,
                  child: Icon(icon, color: theme.colorScheme.onSecondaryContainer),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
                      Text(status, style: theme.textTheme.bodySmall?.copyWith(fontSize: 12)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Text(sub, style: theme.textTheme.bodySmall?.copyWith(fontSize: 12, height: 1.5)),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: actions),
            ],
          ],
        ),
      ),
    );
  }
}
class ActionButton extends StatelessWidget{
  const ActionButton(this.title,this.icon,this.tap,{super.key,this.danger=false});
  final String title;final IconData icon;final VoidCallback tap;final bool danger;
  @override Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OutlinedButton.icon(
      onPressed: tap,
      icon: Icon(icon, size: 16),
      label: Text(title),
      style: OutlinedButton.styleFrom(
        foregroundColor: danger ? scheme.error : scheme.primary,
        side: BorderSide(color: danger ? scheme.error.withValues(alpha: 0.35) : scheme.outlineVariant),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        minimumSize: const Size(0, 44),
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
String statusLabel(String s)=>({'open':'مفتوح','closed':'مغلق','waiting':'في الانتظار','called':'تم النداء','serving':'قيد الخدمة','completed':'مكتمل','cancelled':'ملغى','skipped':'لم يحضر','trial':'تجريبي','active':'نشط','expired':'منتهٍ','monthly':'شهري','yearly':'سنوي','free':'مجاني','deleted':'محذوف','suspended':'معلّق'}[s]??s);
String dateValue(dynamic v)=>v is Timestamp?v.toDate().toIso8601String().substring(0,10):'—';