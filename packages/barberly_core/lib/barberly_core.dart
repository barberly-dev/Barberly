import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_update.dart';
import 'auth_identity.dart';
import 'notifications.dart';
import 'spark_backend.dart';
import 'announcement_center.dart';
import 'engagement_hub.dart';
import 'remote_content.dart';

bool _darkModeEnabled = true;
Color get _ink => _darkModeEnabled
    ? const Color(0xFFF4F1EB)
    : const Color(0xFF14211F);
const _gold = Color(0xFFFFB547);
Color get _cream => _darkModeEnabled
    ? const Color(0xFF0B0B0D)
    : const Color(0xFFF3F6F3);
Color get _muted => _darkModeEnabled
    ? const Color(0xFFB9B0A4)
    : const Color(0xFF73817C);
Color get _line => _darkModeEnabled
    ? const Color(0xFF3A332C)
    : const Color(0xFFE1E9E3);

const _themePreferenceKey = 'barberly_theme_mode_v1';
final ValueNotifier<ThemeMode> _barberlyThemeMode =
    ValueNotifier<ThemeMode>(ThemeMode.dark);

Future<void> _loadThemePreference() async {
  try {
    final preferences = await SharedPreferences.getInstance();
    _darkModeEnabled = (preferences.getString(_themePreferenceKey) ?? 'dark') == 'dark';
    _barberlyThemeMode.value =
        _darkModeEnabled ? ThemeMode.dark : ThemeMode.light;
  } catch (_) {
    _darkModeEnabled = true;
    _barberlyThemeMode.value = ThemeMode.dark;
  }
}

Future<void> _persistThemePreference(ThemeMode mode) async {
  try {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _themePreferenceKey,
      mode == ThemeMode.dark ? 'dark' : 'light',
    );
  } catch (_) {
    // Theme switching remains available for the current session.
  }
}

void _toggleThemeMode() {
  HapticFeedback.selectionClick();
  final next = _barberlyThemeMode.value == ThemeMode.dark
      ? ThemeMode.light
      : ThemeMode.dark;
  _darkModeEnabled = next == ThemeMode.dark;
  _barberlyThemeMode.value = next;
  unawaited(_persistThemePreference(next));
}

Widget _themeModeAction() => IconButton(
      tooltip: _darkModeEnabled ? 'التبديل إلى الوضع النهاري' : 'التبديل إلى الوضع الليلي',
      onPressed: _toggleThemeMode,
      icon: Icon(
        _darkModeEnabled ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
      ),
    );

Widget _openEngagementAction(BuildContext context) => IconButton(
      tooltip: 'اكتشف ستايلك',
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const BarberlyEngagementHub(),
        ),
      ),
      icon: const Icon(Icons.auto_awesome_rounded),
    );

/// Reservation states that still occupy a place in the shop queue.
const activeReservationStatuses = <String>['waiting', 'called', 'serving'];

/// Returns completed reservations ordered by the time the service finished.
/// Older records without completedAt fall back to createdAt.
List<Map<String, dynamic>> sortCompletedReservationRecords(
  Iterable<Map<String, dynamic>> records,
) {
  DateTime? dateOf(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  final completed = records
      .where((record) => record['status'] == 'completed')
      .toList();
  completed.sort((a, b) {
    final aDate = dateOf(a['completedAt']) ??
        dateOf(a['createdAt']) ??
        DateTime.fromMillisecondsSinceEpoch(0);
    final bDate = dateOf(b['completedAt']) ??
        dateOf(b['createdAt']) ??
        DateTime.fromMillisecondsSinceEpoch(0);
    return bDate.compareTo(aDate);
  });
  return completed;
}

/// Returns true at the exact expiry millisecond, matching the trusted backend.
bool isInvitationExpired(int expiresAtMillis, {int? nowMillis}) =>
    expiresAtMillis <= (nowMillis ?? DateTime.now().millisecondsSinceEpoch);

/// Returns a non-negative delay until an invitation should be hidden locally.
Duration invitationExpiryDelay(int expiresAtMillis, {int? nowMillis}) {
  final remaining =
      expiresAtMillis - (nowMillis ?? DateTime.now().millisecondsSinceEpoch);
  return Duration(milliseconds: remaining > 0 ? remaining : 0);
}

/// Normalizes Algerian local and international phone number input to E.164.
String normalizeAlgerianPhone(String input) {
  var value = input.trim().replaceAll(RegExp(r'[\s().-]'), '');
  if (value.startsWith('00')) value = '+${value.substring(2)}';
  if (value.startsWith('+')) return value;
  if (value.startsWith('213')) return '+$value';
  if (value.startsWith('0')) value = value.substring(1);
  return '+213$value';
}

class BarberlyFirebase {
  static String? error;
  static Future<bool> initialize({required String appId}) async {
    await _loadThemePreference();
    const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
    const senderId = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
    const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID',
        defaultValue: 'barberly-1f089');
    if (apiKey.isEmpty || senderId.isEmpty || appId.isEmpty) {
      error = 'Firebase settings are not configured for this Android app.';
      return false;
    }
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
            options: FirebaseOptions(
          apiKey: apiKey,
          appId: appId,
          messagingSenderId: senderId,
          projectId: projectId,
        ));
      }
      error = null;
      return true;
    } catch (e) {
      error = e.toString();
      return false;
    }
  }
}

ThemeData _theme({bool dark = false}) {
  const lightForest = Color(0xFF173D35);
  const darkForest = Color(0xFFFFA726);
  const lightSurface = Color(0xFFFFFFFF);
  const darkSurface = Color(0xFF191919);
  const lightBackground = Color(0xFFF3F6F3);
  const darkBackground = Color(0xFF0B0B0D);
  const lightInk = Color(0xFF14211F);
  const darkInk = Color(0xFFF4F1EB);
  const lightMuted = Color(0xFF73817C);
  const darkMuted = Color(0xFFB9B0A4);
  const lightLine = Color(0xFFE1E9E3);
  const darkLine = Color(0xFF3A332C);

  final forest = dark ? darkForest : lightForest;
  final primary = dark ? const Color(0xFFFFB547) : lightForest;
  final surface = dark ? darkSurface : lightSurface;
  final background = dark ? darkBackground : lightBackground;
  final ink = dark ? darkInk : lightInk;
  final muted = dark ? darkMuted : lightMuted;
  final line = dark ? darkLine : lightLine;
  final scheme = ColorScheme.fromSeed(
    seedColor: forest,
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: primary,
    secondary: dark ? const Color(0xFFFFD166) : _gold,
    surface: surface,
    error: const Color(0xFFFF8A80),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    visualDensity: VisualDensity.standard,
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: ink,
        fontSize: 20,
        fontWeight: FontWeight.w900,
        letterSpacing: -0.4,
      ),
      iconTheme: IconThemeData(color: ink),
    ),
    textTheme: TextTheme(
      displaySmall: TextStyle(color: ink, fontWeight: FontWeight.w900, height: 1.12, letterSpacing: -1),
      headlineSmall: TextStyle(color: ink, fontWeight: FontWeight.w900, height: 1.2, letterSpacing: -0.4),
      titleLarge: TextStyle(color: ink, fontWeight: FontWeight.w900, letterSpacing: -0.3),
      titleMedium: TextStyle(color: ink, fontWeight: FontWeight.w800),
      titleSmall: TextStyle(color: ink, fontWeight: FontWeight.w800),
      bodyLarge: TextStyle(color: ink, height: 1.5),
      bodyMedium: TextStyle(color: muted, height: 1.5),
      bodySmall: TextStyle(color: muted, height: 1.45),
      labelLarge: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.1),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 17, vertical: 17),
      hintStyle: TextStyle(color: dark ? const Color(0xFF91A198) : const Color(0xFFA0ACA5), fontSize: 13),
      labelStyle: TextStyle(color: muted, fontWeight: FontWeight.w600),
      prefixIconColor: muted,
      suffixIconColor: muted,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: line, width: 1.2),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: line, width: 1.2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: primary, width: 1.7),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: const BorderSide(color: Color(0xFFFF8A80)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: const BorderSide(color: Color(0xFFFF8A80), width: 1.6),
      ),
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: line, width: 1),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: dark ? const Color(0xFFFFB547) : forest,
        foregroundColor: dark ? const Color(0xFF17120B) : Colors.white,
        disabledBackgroundColor: dark ? const Color(0xFF3A3025) : const Color(0xFFDCE4DE),
        disabledForegroundColor: dark ? const Color(0xFFB9B0A4) : const Color(0xFF8A9690),
        minimumSize: const Size.fromHeight(60),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: primary,
        side: BorderSide(color: line, width: 1.3),
        minimumSize: const Size.fromHeight(56),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: primary,
        minimumSize: const Size.fromHeight(48),
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 76,
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: dark ? const Color(0xFF344A3B) : const Color(0xFFEAF5D9),
      elevation: 8,
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
        fontSize: 11,
        fontWeight: states.contains(WidgetState.selected) ? FontWeight.w900 : FontWeight.w600,
        color: states.contains(WidgetState.selected) ? primary : muted,
      )),
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
        size: 23,
        color: states.contains(WidgetState.selected) ? primary : muted,
      )),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? const Color(0xFF29382F) : const Color(0xFF14211F),
      contentTextStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: primary,
      linearTrackColor: line,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected) ? primary : const Color(0xFFCBD5CE)),
      trackColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected) ? const Color(0xFFC6F36B) : (dark ? const Color(0xFF34433B) : const Color(0xFFE7ECE8))),
    ),
    dividerTheme: DividerThemeData(color: line, thickness: 1),
  );
}

Widget _barberlyMaterialApp({required String title, required Widget home}) =>
    ValueListenableBuilder<ThemeMode>(
      valueListenable: _barberlyThemeMode,
      builder: (context, mode, _) {
        _darkModeEnabled = mode == ThemeMode.dark;
        return MaterialApp(
          title: title,
          debugShowCheckedModeBanner: false,
          theme: _theme(),
          darkTheme: _theme(dark: true),
          themeMode: mode,
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: home,
        );
      },
    );

class BarberlyCustomerApp extends StatelessWidget {
  const BarberlyCustomerApp(
      {super.key, required this.firebaseReady, required this.scanInvitation});
  final bool firebaseReady;
  final Future<String?> Function(BuildContext) scanInvitation;

  @override
  Widget build(BuildContext context) => _barberlyMaterialApp(
        title: 'BARBERLY',
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: firebaseReady
              ? _AuthGate(
                  role: 'customer',
                  childBuilder: (user) => _CustomerDashboard(
                    user: user,
                    scanInvitation: scanInvitation,
                  ),
                )
              : const _FirebaseSetupPage(appType: 'customer'),
        ),
      );
}

class BarberlyBarberApp extends StatelessWidget {
  const BarberlyBarberApp({super.key, required this.firebaseReady});
  final bool firebaseReady;

  @override
  Widget build(BuildContext context) => _barberlyMaterialApp(
        title: 'BARBERLY للحلاق',
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: firebaseReady
              ? _AuthGate(
                  role: 'barber',
                  childBuilder: (user) => _BarberDashboard(user: user),
                )
              : const _FirebaseSetupPage(appType: 'barber'),
        ),
      );
}

class _FirebaseSetupPage extends StatelessWidget {
  const _FirebaseSetupPage({required this.appType});
  final String appType;
  @override
  Widget build(BuildContext context) {
    final name = appType == 'customer' ? 'تطبيق الزبون' : 'تطبيق الحلاق';
    return Scaffold(
      body: SafeArea(
          child: Center(
              child: SingleChildScrollView(
        padding: const EdgeInsets.all(25),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(children: [
            const _BrandMark(),
            const SizedBox(height: 28),
            Text('إعداد الاتصال الآمن',
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 10),
            Text(
                '$name يحتاج إلى إعداد Firebase الخاص به قبل تسجيل الحسابات ومزامنة الأدوار.',
                textAlign: TextAlign.center),
            const SizedBox(height: 22),
            const _InfoCard(
                icon: Icons.cloud_done_outlined,
                title: 'مشروع Firebase',
                body: 'barberly-1f089'),
            const SizedBox(height: 12),
            const _InfoCard(
                icon: Icons.admin_panel_settings_outlined,
                title: 'الخطوة المطلوبة',
                body:
                    'أضف إعدادات تطبيق Android من Firebase Console إلى متغيرات المستودع ثم أعد البناء.'),
            if (BarberlyFirebase.error != null) ...[
              const SizedBox(height: 12),
              Text(BarberlyFirebase.error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.red, fontSize: 12)),
            ],
            const SizedBox(height: 24),
            Text(
                'لا نعرض بيانات تجريبية أو أزراراً وهمية. ستصبح الحسابات والطوابير متاحة بعد اكتمال الربط.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: _muted, height: 1.6)),
          ]),
        ),
      ))),
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 84,
        height: 84,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? const [Color(0xFF342419), Color(0xFF0B0B0D)]
                : const [Color(0xFF214F43), Color(0xFF102A25)],
          ),
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(color: (dark ? const Color(0xFFFFB547) : const Color(0xFF214F43)).withValues(alpha: .14), blurRadius: 28, offset: const Offset(0, 13)),
          ],
        ),
        child: const Stack(
          alignment: Alignment.center,
          children: [
            Icon(Icons.content_cut_rounded, size: 37, color: _gold),
            Positioned(
              bottom: 10,
              right: 10,
              child: Icon(Icons.circle, size: 7, color: Colors.white),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Text(
        'BARBERLY',
        style: TextStyle(
          color: _ink,
          fontSize: 27,
          fontWeight: FontWeight.w900,
          letterSpacing: 3.2,
        ),
      ),
      const SizedBox(height: 5),
      Text(
        'YOUR TIME. YOUR STYLE.',
        style: TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 2.1),
      ),
    ],
  );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title;
  final String body;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: _line),
    ),
    padding: const EdgeInsets.all(18),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(
            icon,
            color: Theme.of(context).colorScheme.primary,
            size: 24,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(color: _ink, fontWeight: FontWeight.w900, fontSize: 14)),
              const SizedBox(height: 5),
              Text(body, style: TextStyle(fontSize: 12, color: _muted, height: 1.5)),
            ],
          ),
        ),
      ],
    ),
  );
}

class _AuthGate extends StatelessWidget {
  const _AuthGate({required this.role, required this.childBuilder});
  final String role;
  final Widget Function(User) childBuilder;

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const _LoadingPage();
          }
          final user = snapshot.data;
          if (user == null) return _EmailAuthPage(role: role);
          return _ProfileGate(
            user: user,
            role: role,
            child: childBuilder(user),
          );
        },
      );
}

bool isPlatformAccountSuspended(Map<String, dynamic> profile) =>
    profile['platformStatus'] == 'suspended';

class _ProfileGate extends StatelessWidget {
  const _ProfileGate({
    required this.user,
    required this.role,
    required this.child,
  });
  final User user;
  final String role;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('profiles')
            .doc(user.uid)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _InfoPage(
              title: 'تعذر تحميل الحساب',
              message: _friendlyError(snapshot.error!),
            );
          }
          if (!snapshot.hasData) return const _LoadingPage();
          final data = snapshot.data!.data() ?? <String, dynamic>{};
          if (snapshot.data!.exists && isPlatformAccountSuspended(data)) {
            return const _PlatformSuspendedPage();
          }
          if (snapshot.data!.exists && data['role'] != role) {
            return _RoleMismatchPage();
          }
          final name = data['displayName'] as String? ?? user.displayName ?? '';
          final phone = data['phoneNumber'] as String? ?? '';
          if (!snapshot.data!.exists ||
              name.trim().isEmpty ||
              phone.trim().isEmpty) {
            return _ProfileCompletionPage(
              user: user,
              role: role,
              initialName: name,
              initialPhone: phone,
            );
          }
          return child;
        },
      );
}

class _PlatformSuspendedPage extends StatelessWidget {
  const _PlatformSuspendedPage();

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: _cream,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.pause_circle_filled_rounded,
                      size: 76, color: Color(0xFFB54747)),
                  const SizedBox(height: 18),
                  const Text(
                    'تم تعليق الحساب',
                    textDirection: TextDirection.rtl,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'هذا الحساب معلّق حالياً من إدارة BARBERLY. لا يمكن استعمال خدمات المنصة إلى حين إعادة تفعيله. تواصل مع إدارة المنصة عند الحاجة.',
                    textDirection: TextDirection.rtl,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, height: 1.8, color: _muted),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: () => FirebaseAuth.instance.signOut(),
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('تسجيل الخروج'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _ProfileCompletionPage extends StatefulWidget {
  const _ProfileCompletionPage({
    required this.user,
    required this.role,
    this.initialName = '',
    this.initialPhone = '',
  });
  final User user;
  final String role;
  final String initialName;
  final String initialPhone;

  @override
  State<_ProfileCompletionPage> createState() => _ProfileCompletionPageState();
}

class _ProfileCompletionPageState extends State<_ProfileCompletionPage> {
  late final TextEditingController _name =
      TextEditingController(text: widget.initialName);
  late final TextEditingController _phone =
      TextEditingController(text: widget.initialPhone);
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPendingPhone();
  }

  Future<void> _loadPendingPhone() async {
    try {
      final authEmail = widget.user.email?.trim().toLowerCase() ?? '';
      if (authEmail.isEmpty) return;
      final prefs = await SharedPreferences.getInstance();
      final pending = prefs.getString(_pendingPhoneKey(authEmail));
      if (mounted && _phone.text.trim().isEmpty && pending != null) {
        setState(() => _phone.text = pending);
      }
    } catch (_) {
      // Keep manual phone entry available if local storage is unavailable.
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final phoneInput = _phone.text.trim();
    if (name.length < 2) {
      setState(() => _error = 'اكتب اسمك ولقبك باش نكملولك الحساب.');
      return;
    }
    if (!_isValidAlgerianPhone(phoneInput)) {
      setState(() => _error = 'أدخل رقم هاتف جزائري صحيح للتواصل معك.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.user.updateDisplayName(name);
      await widget.user.getIdToken(true);
      final ref = FirebaseFirestore.instance
          .collection('profiles')
          .doc(widget.user.uid);
      final existing = await ref.get();
      if (existing.exists && existing.data()?['role'] != widget.role) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error =
                'هذا البريد مرتبط بنوع حساب آخر. افتح التطبيق المناسب لحسابك.';
          });
        }
        return;
      }
      final values = <String, dynamic>{
        'uid': widget.user.uid,
        'displayName': name,
        'email': isBarberlyPhonePasswordEmail(widget.user.email)
            ? null
            : widget.user.email?.trim().toLowerCase(),
        'phoneNumber': normalizeAlgerianPhone(phoneInput),
        'role': widget.role,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (!existing.exists) {
        values['createdAt'] = FieldValue.serverTimestamp();
      }
      await ref.set(values, SetOptions(merge: true));
      if (widget.user.email != null) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_pendingPhoneKey(widget.user.email!));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _BrandMark(),
                    const SizedBox(height: 30),
                    Text(
                      'باقي غير خطوة صغيرة',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'كمّل معلوماتك باش يكون التواصل مع حلاقك ساهل وآمن.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    TextField(
                      controller: _name,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'الاسم واللقب',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'رقم الهاتف للتواصل',
                        hintText: '05XXXXXXXX',
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'رقمك يبقى خاص، ويظهر غير داخل العلاقة بينك وبين المحل المرتبط بحسابك.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        color: _muted,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: _busy ? null : _save,
                      child: _busy
                          ? const _ButtonLoader()
                          : const Text('حفظ ومتابعة'),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                    const SizedBox(height: 18),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => FirebaseAuth.instance.signOut(),
                      child: const Text('تسجيل الخروج'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class _RoleMismatchPage extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _BrandMark(),
                  const SizedBox(height: 24),
                  const Text(
                    'هذا الحساب مخصص للتطبيق الآخر',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'استعمل تطبيق الحلاق أو تطبيق الزبون المطابق لحسابك.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () => FirebaseAuth.instance.signOut(),
                    child: const Text('تسجيل الخروج'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _InfoPage extends StatelessWidget {
  const _InfoPage({required this.title, required this.message});
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: _InfoCard(
                icon: Icons.error_outline,
                title: title,
                body: message,
              ),
            ),
          ),
        ),
      );
}

class _EmailVerificationPage extends StatefulWidget {
  const _EmailVerificationPage({
    required this.user,
    required this.role,
    required this.childBuilder,
  });
  final User user;
  final String role;
  final Widget Function(User) childBuilder;

  @override
  State<_EmailVerificationPage> createState() => _EmailVerificationPageState();
}

class _EmailVerificationPageState extends State<_EmailVerificationPage> {
  late final TextEditingController _name =
      TextEditingController(text: widget.user.displayName ?? '');
  final _phone = TextEditingController();
  bool _busy = false;
  bool _resending = false;
  User? _verifiedUser;
  String? _message;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPendingPhone();
  }

  Future<void> _loadPendingPhone() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final email = widget.user.email?.trim().toLowerCase() ?? '';
      final value = prefs.getString(_pendingPhoneKey(email));
      if (mounted && value != null && value.isNotEmpty && _phone.text.isEmpty) {
        setState(() => _phone.text = value);
      } else if (mounted &&
          widget.user.phoneNumber != null &&
          _phone.text.isEmpty) {
        setState(() => _phone.text = widget.user.phoneNumber!);
      }
    } catch (_) {
      // The phone field remains available for manual entry if local storage is unavailable.
    }
  }

  Future<void> _resend() async {
    setState(() {
      _resending = true;
      _error = null;
      _message = null;
    });
    try {
      final current = FirebaseAuth.instance.currentUser ?? widget.user;
      await current.sendEmailVerification();
      if (mounted) {
        setState(() {
          _resending = false;
          _message = 'بعثنالك رابط التفعيل من جديد. شوف بريدك الإلكتروني.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _resending = false;
          _error = _friendlyError(e);
        });
      }
    }
  }

  Future<void> _checkVerification() async {
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      final current = FirebaseAuth.instance.currentUser ?? widget.user;
      await current.reload();
      final user = FirebaseAuth.instance.currentUser ?? current;
      if (!user.emailVerified) {
        if (mounted) {
          setState(() {
            _busy = false;
            _message =
                'مازال ما وصلناش تأكيد البريد. افتح الرابط في رسالتك ثم عاود المحاولة.';
          });
        }
        return;
      }
      await user.getIdToken(true);
      final ref = FirebaseFirestore.instance
          .collection('profiles')
          .doc(user.uid);
      final existing = await ref.get();
      if (existing.exists && existing.data()?['role'] != widget.role) {
        if (mounted) {
          setState(() {
            _verifiedUser = user;
            _busy = false;
          });
        }
        return;
      }
      final stored = existing.data() ?? <String, dynamic>{};
      final name = _name.text.trim().isNotEmpty
          ? _name.text.trim()
          : (stored['displayName'] as String? ?? user.displayName ?? '').trim();
      final phoneInput = _phone.text.trim().isNotEmpty
          ? _phone.text.trim()
          : (stored['phoneNumber'] as String? ?? user.phoneNumber ?? '').trim();
      if (name.length < 2) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = 'اكتب اسمك الكامل لإكمال حسابك.';
          });
        }
        return;
      }
      if (!_isValidAlgerianPhone(phoneInput)) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = 'أدخل رقم هاتف جزائري صحيح للتواصل معك.';
          });
        }
        return;
      }
      await user.updateDisplayName(name);
      final values = <String, dynamic>{
        'uid': user.uid,
        'displayName': name,
        'email': user.email!.trim().toLowerCase(),
        'phoneNumber': normalizeAlgerianPhone(phoneInput),
        'role': widget.role,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (!existing.exists) values['createdAt'] = FieldValue.serverTimestamp();
      await ref.set(values, SetOptions(merge: true));
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_pendingPhoneKey(user.email!.trim().toLowerCase()));
      if (mounted) {
        setState(() {
          _verifiedUser = user;
          _busy = false;
          _message = 'تم تأكيد بريدك وتجهيز حسابك بنجاح. مرحبا بيك!';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _friendlyError(e);
        });
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = _verifiedUser;
    if (user != null) {
      return _ProfileGate(
        user: user,
        role: widget.role,
        child: widget.childBuilder(user),
      );
    }
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _BrandMark(),
                  const SizedBox(height: 30),
                  Text(
                    'بريدك هو مفتاح حسابك',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'بعثنالك رابط تفعيل. افتح رسالتك واضغط على الرابط، ومن بعد ارجع لهنا باش نكملولك التسجيل.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  _InfoCard(
                    icon: Icons.mark_email_read_outlined,
                    title: widget.user.email ?? 'البريد الإلكتروني',
                    body: 'تأكد من صندوق الوارد، وحتى مجلد الرسائل غير المرغوب فيها.',
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _name,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'الاسم واللقب',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(
                      labelText: 'رقم الهاتف للتواصل',
                      hintText: '05XXXXXXXX',
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'رقمك يبقى خاص، وما يبان غير داخل المحل المرتبط بحسابك.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: _muted),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _checkVerification,
                    child: _busy
                        ? const _ButtonLoader()
                        : const Text('فعّلت البريد، كمّل التسجيل'),
                  ),
                  OutlinedButton(
                    onPressed: _resending ? null : _resend,
                    child: _resending
                        ? const _ButtonLoader()
                        : const Text('إعادة إرسال رابط التفعيل'),
                  ),
                  if (_message != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        _message!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFF276749)),
                      ),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: _busy || _resending
                        ? null
                        : () => FirebaseAuth.instance.signOut(),
                    child: const Text('تسجيل الخروج'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmailAuthPage extends StatefulWidget {
  const _EmailAuthPage({required this.role});
  final String role;

  @override
  State<_EmailAuthPage> createState() => _EmailAuthPageState();
}

class _EmailAuthPageState extends State<_EmailAuthPage> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _phone = TextEditingController();
  bool _registering = false;
  bool _hidePassword = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final identifier = _email.text.trim();
    final phoneIdentity = _isValidAlgerianPhone(identifier);
    final authEmail = barberlyAuthEmailForIdentifier(identifier);
    final password = _password.text;
    if (!isValidBarberlyLoginIdentifier(identifier)) {
      setState(() => _error = 'أدخل بريداً إلكترونياً أو رقم هاتف جزائري صحيحاً.');
      return;
    }
    if (password.length < 6) {
      setState(() => _error = 'كلمة المرور لازم تكون 6 أحرف على الأقل.');
      return;
    }
    if (_registering) {
      if (_name.text.trim().length < 2) {
        setState(() => _error = 'اكتب اسمك الكامل.');
        return;
      }
      if (!phoneIdentity && !_isValidAlgerianPhone(_phone.text)) {
        setState(() => _error = 'أدخل رقم هاتف جزائري صحيح للتواصل معك.');
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_registering) {
        final normalizedPhone = normalizeAlgerianPhone(
          phoneIdentity ? identifier : _phone.text,
        );
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_pendingPhoneKey(authEmail), normalizedPhone);
        final result =
            await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: authEmail,
          password: password,
        );
        final user = result.user!;
        await user.updateDisplayName(_name.text.trim());
      } else {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: authEmail,
          password: password,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _authMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final customer = widget.role == 'customer';
    final title = customer
        ? 'مرحبا بيك في BARBERLY'
        : 'مرحبا بيك في فضاء الحلاق';
    final subtitle = customer
        ? 'موعدك منظم، ووقتك محفوظ. نخليولك تجربة الحلاقة أسهل.'
        : 'نظّم خدمتك، تابع أدوارك، وخلي وقتك لزبائنك.';
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _BrandMark(),
                  const SizedBox(height: 32),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(subtitle, textAlign: TextAlign.center),
                  const SizedBox(height: 25),
                  if (_registering) ...[
                    TextField(
                      controller: _name,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'الاسم واللقب',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (!_isValidAlgerianPhone(_email.text)) ...[
                      TextField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        textDirection: TextDirection.ltr,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'رقم الهاتف للتواصل',
                          hintText: '05XXXXXXXX',
                          prefixIcon: Icon(Icons.phone_outlined),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.text,
                    autocorrect: false,
                    textDirection: TextDirection.ltr,
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'البريد الإلكتروني أو رقم الهاتف',
                      hintText: 'name@example.com أو 05XXXXXXXX',
                      prefixIcon: Icon(Icons.alternate_email_rounded),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _password,
                    obscureText: _hidePassword,
                    textDirection: TextDirection.ltr,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _busy ? null : _submit(),
                    decoration: InputDecoration(
                      labelText: 'كلمة المرور',
                      prefixIcon: const Icon(Icons.lock_outline_rounded),
                      suffixIcon: IconButton(
                        onPressed: () => setState(
                          () => _hidePassword = !_hidePassword,
                        ),
                        icon: Icon(_hidePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined),
                      ),
                    ),
                  ),
                  if (_registering) ...[
                    const SizedBox(height: 9),
                    Text(
                      _isValidAlgerianPhone(_email.text)
                          ? 'سيُستخدم هذا الرقم للدخول والتواصل. لا نطلب رمز SMS أو تأكيد بريد.'
                          : 'رقم الهاتف مطلوب للتواصل فقط. لا نطلب رمز SMS أو تأكيد بريد.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: _muted),
                    ),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const _ButtonLoader()
                        : Text(
                            _registering
                                ? 'إنشاء حساب'
                                : 'دخول لحسابك',
                          ),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                              _registering = !_registering;
                              _error = null;
                            }),
                    child: Text(_registering
                        ? 'عندك حساب من قبل؟ سجّل الدخول'
                        : 'أول مرة معانا؟ أنشئ حسابك'),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  const SizedBox(height: 16),
                  Text(
                    'BARBERLY — تجربة أهدأ، دور أوضح، ووقت أحسن.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: _muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LegacyAccountUpgradePage extends StatefulWidget {
  const _LegacyAccountUpgradePage({
    required this.user,
    required this.role,
    required this.childBuilder,
  });
  final User user;
  final String role;
  final Widget Function(User) childBuilder;

  @override
  State<_LegacyAccountUpgradePage> createState() =>
      _LegacyAccountUpgradePageState();
}

class _LegacyAccountUpgradePageState extends State<_LegacyAccountUpgradePage> {
  late final TextEditingController _name =
      TextEditingController(text: widget.user.displayName ?? '');
  late final TextEditingController _phone =
      TextEditingController(text: widget.user.phoneNumber ?? '');
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hidePassword = true;
  User? _linkedUser;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _upgrade() async {
    final email = _email.text.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'أدخل بريداً إلكترونياً صحيحاً.');
      return;
    }
    if (_password.text.length < 6) {
      setState(() => _error = 'كلمة المرور لازم تكون 6 أحرف على الأقل.');
      return;
    }
    if (_name.text.trim().length < 2 || !_isValidAlgerianPhone(_phone.text)) {
      setState(() => _error = 'تأكد من الاسم الكامل ورقم الهاتف.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final credential = EmailAuthProvider.credential(
        email: email,
        password: _password.text,
      );
      final linked = await widget.user.linkWithCredential(credential);
      final user = linked.user ?? FirebaseAuth.instance.currentUser!;
      await user.updateDisplayName(_name.text.trim());
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _pendingPhoneKey(email),
        normalizeAlgerianPhone(_phone.text),
      );
      if (mounted) setState(() => _linkedUser = user);
      await user.sendEmailVerification();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _authMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final linkedUser = _linkedUser;
    if (linkedUser != null) {
      return _EmailVerificationPage(
        user: linkedUser,
        role: widget.role,
        childBuilder: widget.childBuilder,
      );
    }
    return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _BrandMark(),
                    const SizedBox(height: 28),
                    Text(
                      'نحافظو على حسابك ونطوّروه',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'هذا الحساب أُنشئ بالطريقة القديمة. زيد بريدك وكلمة مرور، ونربطوه بحسابك الحالي بلا ما نبدلو بياناتك.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _name,
                      decoration: const InputDecoration(
                        labelText: 'الاسم واللقب',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'رقم الهاتف للتواصل',
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'البريد الإلكتروني الجديد',
                        prefixIcon: Icon(Icons.alternate_email_rounded),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _password,
                      obscureText: _hidePassword,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: 'كلمة المرور',
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                          onPressed: () => setState(
                            () => _hidePassword = !_hidePassword,
                          ),
                          icon: Icon(_hidePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: _busy ? null : _upgrade,
                      child: _busy
                          ? const _ButtonLoader()
                          : const Text('ربط الحساب وإرسال رابط التفعيل'),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                    const SizedBox(height: 14),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => FirebaseAuth.instance.signOut(),
                      child: const Text('تسجيل الخروج'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
  }
}

bool _isValidAlgerianPhone(String value) {
  if (value.trim().isEmpty) return false;
  final normalized = normalizeAlgerianPhone(value);
  return RegExp(r'^\+213[0-9]{9}$').hasMatch(normalized);
}

String _pendingPhoneKey(String email) =>
    'barberly.pendingPhone.' + email.trim().toLowerCase();

String _authMessage(Object error) {
  if (error is FirebaseAuthException) {
    switch (error.code) {
      case 'invalid-email':
        return 'البريد الإلكتروني أو رقم الهاتف غير صحيح.';
      case 'email-already-in-use':
        return 'هذا البريد أو رقم الهاتف مسجل من قبل. سجّل الدخول بدل إنشاء حساب جديد.';
      case 'weak-password':
        return 'اختار كلمة مرور أقوى، على الأقل 6 أحرف.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'رقم الهاتف أو البريد أو كلمة المرور غير صحيحة.';
      case 'user-disabled':
        return 'هذا الحساب موقوف. تواصل مع الدعم.';
      case 'too-many-requests':
        return 'محاولات كثيرة في وقت قصير. عاود بعد قليل.';
      case 'network-request-failed':
        return 'تحقق من اتصال الإنترنت وحاول من جديد.';
      case 'credential-already-in-use':
        return 'هذا البريد مرتبط بحساب آخر. سجّل بذلك الحساب أولاً.';
      case 'provider-already-linked':
        return 'البريد الإلكتروني مربوط بهذا الحساب من قبل.';
      default:
        return error.message ?? 'تعذر إكمال العملية. حاول مرة أخرى.';
    }
  }
  return _friendlyError(error);
}

class _CustomerDashboard extends StatelessWidget {
  const _CustomerDashboard({required this.user, required this.scanInvitation});
  final User user;
  final Future<String?> Function(BuildContext) scanInvitation;
  @override
  Widget build(BuildContext context) =>
      StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('profiles')
            .doc(user.uid)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError)
            return _InfoPage(
                title: 'تعذر تحميل حسابك',
                message: _friendlyError(snapshot.error!));
          if (!snapshot.hasData) return const _LoadingPage();
          final profile = snapshot.data!.data() ?? {};
          final shopId = profile['shopId'] as String?;
          if (shopId == null || shopId.isEmpty) {
            return _CustomerJoinPage(
                user: user,
                onScan: () async {
                  final token = await scanInvitation(context);
                  if (token == null || token.isEmpty) return;
                  try {
                    final parts = token.split('|');
                    if (parts.length != 2 ||
                        parts[0].isEmpty ||
                        parts[1].isEmpty) {
                      throw StateError(
                        'رمز الدعوة غير صالح. امسح رمز QR الذي يعرضه الحلاق.',
                      );
                    }
                    await SparkBackend.joinShop(
                      uid: user.uid,
                      shopId: parts[0],
                      token: parts[1],
                    );
                  } catch (e) {
                    if (context.mounted)
                      _showMessage(context, _friendlyError(e));
                  }
                });
          }
          return _CustomerShopPage(
              user: user,
              shopId: shopId,
              shopName: profile['shopName'] as String? ?? 'محل الحلاقة');
        },
      );
}

class _CustomerJoinPage extends StatelessWidget {
  const _CustomerJoinPage({required this.user, required this.onScan});
  final User user;
  final VoidCallback onScan;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('BARBERLY'), actions: [
          BarberlyAnnouncementAction(uid: user.uid, audience: 'customers'),
          _openEngagementAction(context),
          _themeModeAction(),
          IconButton(
              tooltip: 'تسجيل الخروج',
              onPressed: () => FirebaseAuth.instance.signOut(),
              icon: const Icon(Icons.logout_rounded))
        ]),
        body: SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
            const SizedBox(height: 28),
            const _BrandMark(),
            const SizedBox(height: 30),
            Text('خليك مرتاح… دورك علينا',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 10),
            const Text(
              'تربط بحلاقك في ثلاث خطوات بسيطة:',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 14),
            const _CustomerOnboardingStep(
              number: '1',
              title: 'استلم دعوة حلاقك',
              subtitle: 'اطلب منه رمز BARBERLY الخاص بك.',
            ),
            const SizedBox(height: 7),
            const _CustomerOnboardingStep(
              number: '2',
              title: 'امسح رمز QR',
              subtitle: 'وجّه كاميرا هاتفك إلى الرمز.',
            ),
            const SizedBox(height: 7),
            const _CustomerOnboardingStep(
              number: '3',
              title: 'تابع دورك بسهولة',
              subtitle: 'شاهد رقمك والوقت المتوقع من التطبيق.',
            ),
            const SizedBox(height: 16),
            Card(
                child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(children: [
                const Icon(Icons.qr_code_2_rounded, size: 58, color: _gold),
                const SizedBox(height: 12),
                Text('حلاقك بعثلك دعوة؟',
                    style: TextStyle(
                        color: _ink,
                        fontWeight: FontWeight.w800,
                        fontSize: 17)),
                const SizedBox(height: 8),
                const Text(
                    'امسح الرمز اللي يعطيهولك حلاقك، ونربطولك حسابك بالمحل في لحظات.',
                    textAlign: TextAlign.center),
                const SizedBox(height: 18),
                FilledButton.icon(
                    onPressed: onScan,
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: const Text('اربط حسابك بالمحل')),
              ]),
            )),
            const SizedBox(height: 16),
            Text(
                'مرحبا بيك، ' +
                    (user.displayName ?? 'زبون BARBERLY'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: _muted)),
                ],
              ),
            ),
          ),
        ),
      );
}

class _CustomerOnboardingStep extends StatelessWidget {
  const _CustomerOnboardingStep({
    required this.number,
    required this.title,
    required this.subtitle,
  });

  final String number;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              number,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(subtitle, style: TextStyle(color: _muted, fontSize: 11)),
              ],
            ),
          ),
        ],
      );
}

class _CustomerShopPage extends StatefulWidget {
  const _CustomerShopPage(
      {required this.user, required this.shopId, required this.shopName});
  final User user;
  final String shopId;
  final String shopName;
  @override
  State<_CustomerShopPage> createState() => _CustomerShopPageState();
}

class _CustomerShopPageState extends State<_CustomerShopPage> {
  bool _busy = false;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
      _activeReservationSubscription;

  @override
  void initState() {
    super.initState();
    unawaited(BarberlyNotificationService.instance.initialize());
    unawaited(BarberlyNotificationService.instance.watchPlatformAnnouncements(audience: 'customers'));
    final activeRef = FirebaseFirestore.instance
        .collection('activeReservations')
        .doc(widget.user.uid);
    _activeReservationSubscription = activeRef.snapshots().listen((snapshot) {
      final active = snapshot.data();
      final reservationId = active?['reservationId'] as String?;
      if (reservationId == null || reservationId.isEmpty) {
        unawaited(
            BarberlyNotificationService.instance.stopCustomerReservationWatch());
        return;
      }
      unawaited(BarberlyNotificationService.instance.watchCustomerReservation(
        uid: widget.user.uid,
        shopId: widget.shopId,
        reservationId: reservationId,
      ));
    });
  }

  @override
  void dispose() {
    _activeReservationSubscription?.cancel();
    unawaited(BarberlyNotificationService.instance.stopCustomerReservationWatch());
    unawaited(BarberlyNotificationService.instance.stopPlatformAnnouncementWatch());
    super.dispose();
  }
  Future<void> _reserve() async {
    HapticFeedback.selectionClick();
    setState(() => _busy = true);
    try {
      final result = await SparkBackend.createReservation(
        uid: widget.user.uid,
        shopId: widget.shopId,
      );
      if (mounted)
        _showMessage(
            context,
            'تم حجز دورك رقم ' +
                result['queueNumber'].toString() +
                '. الانتظار المتوقع ' +
                result['estimatedWaitMinutes'].toString() +
                ' دقيقة.');
    } catch (e) {
      if (mounted) _showMessage(context, _friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel(String id) async {
    HapticFeedback.selectionClick();
    setState(() => _busy = true);
    try {
      await SparkBackend.transitionReservation(
        uid: widget.user.uid,
        shopId: widget.shopId,
        reservationId: id,
        nextStatus: 'cancelled',
      );
    } catch (e) {
      if (mounted) _showMessage(context, _friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shopRef =
        FirebaseFirestore.instance.collection('shops').doc(widget.shopId);
    final activeRef = FirebaseFirestore.instance
        .collection('activeReservations')
        .doc(widget.user.uid);
    return Scaffold(
      appBar: AppBar(title: const Text('دوري'), actions: [
        BarberlyAnnouncementAction(uid: widget.user.uid, audience: 'customers'),
        _openEngagementAction(context),
        _themeModeAction(),
        IconButton(
            onPressed: () => FirebaseAuth.instance.signOut(),
            icon: const Icon(Icons.logout_rounded))
      ]),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: shopRef.snapshots(),
        builder: (context, shopSnapshot) {
          if (shopSnapshot.hasError)
            return Center(
                child: _InfoCard(
                    icon: Icons.cloud_off_outlined,
                    title: 'تعذر الاتصال بالمحل',
                    body: _friendlyError(shopSnapshot.error!)));
          if (!shopSnapshot.hasData) return const _LoadingPage();
          final shop = shopSnapshot.data?.data() ?? {};
          if (shop.isEmpty)
            return const Center(
                child: _InfoCard(
                    icon: Icons.store_outlined,
                    title: 'المحل غير متاح',
                    body: 'تعذر العثور على بيانات هذا المحل.'));
          final name = shop['name'] as String? ?? widget.shopName;
          final subscriptionActive = isShopSubscriptionActive(shop);
          final open = shop['status'] == 'open' && subscriptionActive;
          return ListView(padding: const EdgeInsets.all(20), children: [
            _WelcomeCard(
                title: name,
                subtitle: !subscriptionActive
                    ? 'الاشتراك غير نشط، المحل لا يستقبل الحجوزات حالياً'
                    : open
                        ? 'المحل يستقبل الحجوزات'
                        : 'المحل لا يستقبل الحجوزات حالياً',
                status: !subscriptionActive ? 'الاشتراك منتهٍ' : open ? 'مفتوح' : 'مغلق',
                isOpen: open),
            const SizedBox(height: 12),
            const BarberlyRemoteContentCard(audience: 'customers'),
            _ShopRatingSummary(shop: shop),
            const SizedBox(height: 8),
            _ShopReviewsList(shopId: widget.shopId, compact: true),
            const SizedBox(height: 16),
            StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: activeRef.snapshots(),
              builder: (context, activeSnapshot) {
                if (activeSnapshot.hasError)
                  return _InfoCard(
                      icon: Icons.cloud_off_outlined,
                      title: 'تعذر تحميل دورك',
                      body: _friendlyError(activeSnapshot.error!));
                if (!activeSnapshot.hasData)
                  return const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(child: CircularProgressIndicator()));
                final active = activeSnapshot.data?.data();
                if (active == null) {
                  return Card(
                      child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(children: [
                      const Icon(Icons.confirmation_number_outlined,
                          color: _gold, size: 52),
                      const SizedBox(height: 12),
                      Text('لا يوجد لديك دور نشط',
                          style: TextStyle(
                              color: _ink,
                              fontWeight: FontWeight.w800,
                              fontSize: 18)),
                      const SizedBox(height: 8),
                      const Text(
                          'احجز دورك الآن، وسيظهر رقمك وحالة طلبك هنا مباشرة.',
                          textAlign: TextAlign.center),
                      const SizedBox(height: 18),
                      FilledButton(
                          onPressed: (_busy || !open) ? null : _reserve,
                          child: _busy
                              ? const _ButtonLoader()
                              : const Text('احجز دوري الآن')),
                    ]),
                  ));
                }
                final reservationId = active['reservationId'] as String?;
                if (reservationId == null) return const SizedBox.shrink();
                return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  stream: shopRef
                      .collection('reservations')
                      .doc(reservationId)
                      .snapshots(),
                  builder: (context, reservationSnapshot) {
                    if (reservationSnapshot.hasError)
                      return _InfoCard(
                          icon: Icons.cloud_off_outlined,
                          title: 'تعذر تحديث دورك',
                          body: _friendlyError(reservationSnapshot.error!));
                    if (!reservationSnapshot.hasData)
                      return const Padding(
                          padding: EdgeInsets.all(20),
                          child: Center(child: CircularProgressIndicator()));
                    final reservation = reservationSnapshot.data?.data();
                    if (reservation == null)
                      return const _InfoCard(
                          icon: Icons.hourglass_empty,
                          title: 'الحجز غير متاح',
                          body: 'لا يمكن العثور على تفاصيل الدور الحالي.');
                    final status =
                        reservation['status'] as String? ?? 'waiting';
                    return Card(
                        child: Padding(
                      padding: const EdgeInsets.all(22),
                      child: Column(children: [
                        Text('رقم دورك',
                            style: TextStyle(
                                color: _muted, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 5),
                        Text(reservation['queueNumber'].toString(),
                            style: TextStyle(
                                color: _ink,
                                fontSize: 54,
                                fontWeight: FontWeight.w900)),
                        const SizedBox(height: 8),
                        _StatusPill(status: status),
                        if (status == 'called') ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Theme.of(context).brightness == Brightness.dark
                                  ? const Color(0xFF453A25)
                                  : const Color(0xFFFFF3D9),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                  color: _gold.withValues(alpha: 0.55)),
                            ),
                            child: Row(children: [
                              Icon(
                                Icons.notifications_active_rounded,
                                color: Theme.of(context).brightness == Brightness.dark
                                    ? const Color(0xFFFFD98A)
                                    : const Color(0xFF9A6817),
                                size: 26,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'الحلاق يناديك الآن! توجّه إلى المحل، دورك وصل.',
                                  style: TextStyle(
                                    color: Theme.of(context).brightness == Brightness.dark
                                        ? const Color(0xFFFFE8B8)
                                        : const Color(0xFF76500F),
                                    fontWeight: FontWeight.w800,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                            ]),
                          ),
                        ],
                        const SizedBox(height: 18),
                        _CustomerQueuePosition(
                          shopId: widget.shopId,
                          queueNumber:
                              (reservation['queueNumber'] as num?)?.toInt() ?? 0,
                          serviceMinutes:
                              (shop['averageServiceMinutes'] as num?)?.toInt() ?? 20,
                          status: status,
                        ),
                        if (status == 'waiting') ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const BarberlyEngagementHub(),
                              ),
                            ),
                            icon: const Icon(Icons.auto_awesome_rounded),
                            label: const Text('استكشف قصّات جديدة أثناء الانتظار'),
                          ),
                        ],
                        const SizedBox(height: 12),
                        _Metric(
                            value: _statusLabel(status),
                            label: 'حالة الدور'),
                        const SizedBox(height: 18),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            minHeight: 7,
                            value: switch (status) {
                              'called' => 0.66,
                              'serving' || 'completed' => 1,
                              _ => 0.28,
                            },
                            backgroundColor: _line,
                            valueColor:
                                const AlwaysStoppedAnimation<Color>(_gold),
                          ),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                            'تتحدث حالة الدور تلقائياً عند تقدم الطابور.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12)),
                        if (status == 'waiting' || status == 'called') ...[
                          const SizedBox(height: 15),
                          OutlinedButton(
                              onPressed:
                                  _busy ? null : () => _cancel(reservationId),
                              child: const Text('إلغاء الحجز')),
                        ],
                      ]),
                    ));
                  },
                );
              },
            ),
            const SizedBox(height: 18),
            _CustomerHistorySection(shopId: widget.shopId, uid: widget.user.uid),
            const SizedBox(height: 18),
            const BarberlyUpdateCard(appId: 'customer'),
          ]);
        },
      ),
    );
  }
}

class _BarberDashboard extends StatelessWidget {
  const _BarberDashboard({required this.user});
  final User user;
  @override
  Widget build(BuildContext context) =>
      StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('profiles')
            .doc(user.uid)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError)
            return _InfoPage(
                title: 'تعذر تحميل حساب الحلاق',
                message: _friendlyError(snapshot.error!));
          if (!snapshot.hasData) return const _LoadingPage();
          final profile = snapshot.data!.data() ?? {};
          final shopId = profile['shopId'] as String?;
          return (shopId == null || shopId.isEmpty)
              ? _CreateShopPage(user: user)
              : _BarberShopHome(user: user, shopId: shopId);
        },
      );
}

class _CreateShopPage extends StatefulWidget {
  const _CreateShopPage({required this.user});
  final User user;
  @override
  State<_CreateShopPage> createState() => _CreateShopPageState();
}

class _CreateShopPageState extends State<_CreateShopPage> {
  final _name = TextEditingController();
  final _city = TextEditingController(text: 'وهران');
  final _phone = TextEditingController();
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _name.dispose();
    _city.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_name.text.trim().length < 2) {
      setState(() => _error = 'أدخل اسم المحل.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await SparkBackend.createShop(
        uid: widget.user.uid,
        name: _name.text.trim(),
        city: _city.text.trim(),
        phone: _phone.text.trim(),
      );
    } catch (e) {
      if (mounted)
        setState(() {
          _error = _friendlyError(e);
          _busy = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('إعداد المحل'), actions: [
          BarberlyAnnouncementAction(uid: widget.user.uid, audience: 'barbers'),
          _themeModeAction(),
          IconButton(
              onPressed: () => FirebaseAuth.instance.signOut(),
              icon: const Icon(Icons.logout_rounded))
        ]),
        body: ListView(padding: const EdgeInsets.all(22), children: [
          const _BrandMark(),
          const SizedBox(height: 28),
          Text('خلّي خدمتك تمشي بنظام',
              style: Theme.of(context).textTheme.headlineSmall,
              textAlign: TextAlign.center),
          const SizedBox(height: 8),
          const Text(
              'عرّفنا بمحلّك، ومن بعد تقدر تبعث دعوات خاصة لزبائنك وتسيّر الطابور بكل سهولة.',
              textAlign: TextAlign.center),
          const SizedBox(height: 24),
          TextField(
              controller: _name,
              decoration: const InputDecoration(
                  labelText: 'اسم محل الحلاقة',
                  prefixIcon: Icon(Icons.storefront_outlined))),
          const SizedBox(height: 12),
          TextField(
              controller: _city,
              decoration: const InputDecoration(
                  labelText: 'المدينة',
                  prefixIcon: Icon(Icons.location_city_outlined))),
          const SizedBox(height: 12),
          TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                  labelText: 'هاتف المحل (اختياري)',
                  prefixIcon: Icon(Icons.phone_outlined))),
          if (_error != null)
            Padding(
                padding: const EdgeInsets.only(top: 12),
                child:
                    Text(_error!, style: const TextStyle(color: Colors.red))),
          const SizedBox(height: 20),
          FilledButton(
              onPressed: _busy ? null : _create,
              child: _busy
                  ? const _ButtonLoader()
                  : const Text('إنشاء المحل والمتابعة')),
        ]),
      );
}

class _BarberShopHome extends StatefulWidget {
  const _BarberShopHome({required this.user, required this.shopId});
  final User user;
  final String shopId;
  @override
  State<_BarberShopHome> createState() => _BarberShopHomeState();
}

class _BarberShopHomeState extends State<_BarberShopHome> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    unawaited(BarberlyNotificationService.instance.watchBarberBookings(widget.shopId));
    unawaited(BarberlyNotificationService.instance.watchPlatformAnnouncements(audience: 'barbers'));
  }

  @override
  void dispose() {
    unawaited(BarberlyNotificationService.instance.stopBarberWatch());
    unawaited(BarberlyNotificationService.instance.stopPlatformAnnouncementWatch());
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final ref =
        FirebaseFirestore.instance.collection('shops').doc(widget.shopId);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: ref.snapshots(),
      builder: (context, snapshot) {
        final shop = snapshot.data?.data() ?? {};
        final shopName = shop['name'] as String? ?? 'محلي';
        return Scaffold(
          appBar: AppBar(
            title:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('BARBERLY',
                  style: TextStyle(fontSize: 16, letterSpacing: 1.4)),
              Text(shopName,
                  style: TextStyle(
                      fontSize: 11,
                      color: _muted,
                      fontWeight: FontWeight.w500)),
            ]),
            actions: [
              BarberlyAnnouncementAction(uid: widget.user.uid, audience: 'barbers'),
              _themeModeAction(),
              IconButton(
                  tooltip: 'تسجيل الخروج',
                  onPressed: () => FirebaseAuth.instance.signOut(),
                  icon: const Icon(Icons.logout_rounded))
            ],
          ),
          body: IndexedStack(index: _tab, children: [
            _QueueTab(shopId: widget.shopId, shop: shop),
            _InvitationsTab(shopId: widget.shopId, shopName: shopName),
            _BarberStatsTab(shopId: widget.shopId),
            _ShopSettingsTab(shopId: widget.shopId, shop: shop),
            _ShopReviewsTab(shopId: widget.shopId, shop: shop),
          ]),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (value) => setState(() => _tab = value),
            destinations: const [
              NavigationDestination(
                  icon: Icon(Icons.format_list_numbered_rounded),
                  label: 'الطابور'),
              NavigationDestination(
                  icon: Icon(Icons.qr_code_2_rounded), label: 'دعوات QR'),
              NavigationDestination(
                  icon: Icon(Icons.insights_rounded), label: 'الإحصائيات'),
              NavigationDestination(
                  icon: Icon(Icons.tune_rounded), label: 'المحل'),
              NavigationDestination(
                  icon: Icon(Icons.star_rounded), label: 'التقييمات'),
            ],
          ),
        );
      },
    );
  }
}


class _RatingStars extends StatelessWidget {
  const _RatingStars({required this.rating, this.size = 18});
  final int rating;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(
          5,
          (index) => Icon(
            index < rating ? Icons.star_rounded : Icons.star_outline_rounded,
            size: size,
            color: const Color(0xFFE5A72E),
          ),
        ),
      );
}

class _ShopRatingSummary extends StatelessWidget {
  const _ShopRatingSummary({required this.shop});
  final Map<String, dynamic> shop;

  @override
  Widget build(BuildContext context) {
    final count = (shop['ratingCount'] as num?)?.toInt() ?? 0;
    final total = (shop['ratingTotal'] as num?)?.toInt() ?? 0;
    final average = count > 0 ? total / count : 0.0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(Icons.star_rounded, color: Color(0xFFE5A72E), size: 30),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('تقييم الخدمة',
                      style: TextStyle(color: _ink, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text(
                    count == 0
                        ? 'لا توجد تقييمات بعد'
                        : '${average.toStringAsFixed(1)} من 5 · ${count.toString()} تقييم',
                    style: TextStyle(color: _muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            if (count > 0) _RatingStars(rating: average.round()),
          ],
        ),
      ),
    );
  }
}

class _ShopReviewsList extends StatelessWidget {
  const _ShopReviewsList({required this.shopId, this.compact = false});
  final String shopId;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final query = FirebaseFirestore.instance
        .collection('shops')
        .doc(shopId)
        .collection('reviews')
        .orderBy('createdAt', descending: true)
        .limit(compact ? 5 : 30);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: query.snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const _InfoCard(
            icon: Icons.error_outline,
            title: 'تعذر تحميل التقييمات',
            body: 'تحقق من اتصال الإنترنت ثم أعد المحاولة.',
          );
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final docs = snapshot.data!.docs;
        if (docs.isEmpty) {
          return compact
              ? const SizedBox.shrink()
              : const _InfoCard(
                  icon: Icons.star_outline_rounded,
                  title: 'لا توجد تقييمات بعد',
                  body: 'ستظهر تقييمات الزبائن بعد إكمال الخدمات.',
                );
        }
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!compact)
                  Text('آراء الزبائن',
                      style: TextStyle(
                          color: _ink, fontWeight: FontWeight.w900)),
                if (!compact) const SizedBox(height: 8),
                for (var index = 0; index < docs.length; index++) ...[
                  if (index > 0) const Divider(height: 18),
                  Builder(builder: (context) {
                    final data = docs[index].data();
                    final rawRating = data['rating'];
                    final rating =
                        rawRating is num ? rawRating.toInt().clamp(1, 5).toInt() : 0;
                    final createdAt = data['createdAt'];
                    final date = createdAt is Timestamp
                        ? MaterialLocalizations.of(context)
                            .formatMediumDate(createdAt.toDate())
                        : 'تقييم حديث';
                    return Row(
                      children: [
                        _RatingStars(rating: rating, size: 16),
                        const Spacer(),
                        Text(date,
                            style: TextStyle(
                                color: _muted, fontSize: 11)),
                      ],
                    );
                  }),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ShopReviewsTab extends StatelessWidget {
  const _ShopReviewsTab({required this.shopId, required this.shop});
  final String shopId;
  final Map<String, dynamic> shop;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const _WelcomeCard(
            title: 'تقييمات الزبائن',
            subtitle: 'التقييمات التي تركها زبائن محلك بعد إكمال الخدمة.',
            status: 'شفاف',
            isOpen: true,
          ),
          const SizedBox(height: 12),
          _ShopRatingSummary(shop: shop),
          _ShopReviewsList(shopId: shopId),
        ],
      );
}

class _CustomerHistorySection extends StatelessWidget {
  const _CustomerHistorySection({required this.shopId, required this.uid});
  final String shopId;
  final String uid;

  @override
  Widget build(BuildContext context) {
    final query = FirebaseFirestore.instance
        .collection('shops')
        .doc(shopId)
        .collection('reservations')
        .where('customerId', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .limit(20);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('سجل زياراتي',
            style: TextStyle(
                color: _ink, fontWeight: FontWeight.w900, fontSize: 17)),
        const SizedBox(height: 8),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: query.snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const _InfoCard(
                icon: Icons.error_outline,
                title: 'تعذر تحميل سجل الزيارات',
                body: 'تحقق من اتصال الإنترنت ثم أعد المحاولة.',
              );
            }
            if (!snapshot.hasData) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final docs = snapshot.data!.docs;
            if (docs.isEmpty) {
              return const _InfoCard(
                icon: Icons.history_rounded,
                title: 'لا توجد زيارات سابقة',
                body: 'ستظهر خدماتك المكتملة هنا.',
              );
            }
            return Column(
              children: docs
                  .map((doc) => _CustomerHistoryTile(
                        shopId: shopId,
                        reservation: doc,
                      ))
                  .toList(),
            );
          },
        ),
      ],
    );
  }
}

class _CustomerHistoryTile extends StatelessWidget {
  const _CustomerHistoryTile({
    required this.shopId,
    required this.reservation,
  });
  final String shopId;
  final QueryDocumentSnapshot<Map<String, dynamic>> reservation;

  Future<void> _rate(BuildContext context) async {
    final rating = await showDialog<int>(
      context: context,
      builder: (_) => const _RateReservationDialog(),
    );
    if (rating == null) return;
    try {
      await SparkBackend.submitRating(
        uid: FirebaseAuth.instance.currentUser!.uid,
        shopId: shopId,
        reservationId: reservation.id,
        rating: rating,
      );
      if (context.mounted) _showMessage(context, 'شكراً لك على تقييم الخدمة.');
    } catch (error) {
      if (context.mounted) _showMessage(context, _friendlyError(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = reservation.data();
    final status = data['status'] as String? ?? '';
    final createdAt = data['createdAt'];
    final date = createdAt is Timestamp
        ? MaterialLocalizations.of(context).formatMediumDate(createdAt.toDate())
        : 'تاريخ غير متاح';
    final reviewRef = FirebaseFirestore.instance
        .collection('shops')
        .doc(shopId)
        .collection('reviews')
        .doc(reservation.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _cream,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                (data['queueNumber'] ?? '—').toString(),
                style: TextStyle(
                    color: _ink, fontWeight: FontWeight.w900, fontSize: 17),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(date,
                      style: TextStyle(
                          color: _ink, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  _StatusPill(status: status),
                ],
              ),
            ),
            if (status == 'completed')
              StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: reviewRef.snapshots(),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    );
                  }
                  final review = snapshot.data!.data();
                  if (review != null) {
                    final value = review['rating'];
                    return _RatingStars(
                      rating: value is num ? value.toInt().clamp(1, 5).toInt() : 0,
                      size: 16,
                    );
                  }
                  return TextButton(
                    onPressed: () => _rate(context),
                    child: const Text('قيّم الخدمة'),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _RateReservationDialog extends StatefulWidget {
  const _RateReservationDialog();

  @override
  State<_RateReservationDialog> createState() =>
      _RateReservationDialogState();
}

class _RateReservationDialogState extends State<_RateReservationDialog> {
  int _rating = 0;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('كيف كانت الخدمة؟'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('اختر تقييماً من نجمة إلى خمس نجوم.'),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                5,
                (index) => IconButton(
                  onPressed: () => setState(() => _rating = index + 1),
                  icon: Icon(
                    index < _rating
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    color: const Color(0xFFE5A72E),
                    size: 30,
                  ),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: _rating == 0
                ? null
                : () => Navigator.pop(context, _rating),
            child: const Text('إرسال التقييم'),
          ),
        ],
      );
}

Future<void> _showCustomerVisitHistory(
  BuildContext context,
  String shopId,
  Map<String, dynamic> customer,
) async {
  final customerId = customer['customerId'] as String?;
  final phone = customer['customerPhone'] as String? ?? '';
  if ((customerId == null || customerId.isEmpty) &&
      !_isValidAlgerianPhone(phone)) {
    _showMessage(context, 'لا يوجد رقم أو حساب يمكن البحث به عن زيارات سابقة.');
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (_) => _CustomerVisitHistoryDialog(
      shopId: shopId,
      customerId: customerId,
      phone: phone,
      customerName: customer['customerName'] as String? ?? 'الزبون',
    ),
  );
}

class _CustomerVisitHistoryDialog extends StatefulWidget {
  const _CustomerVisitHistoryDialog({
    required this.shopId,
    required this.customerId,
    required this.phone,
    required this.customerName,
  });
  final String shopId;
  final String? customerId;
  final String phone;
  final String customerName;

  @override
  State<_CustomerVisitHistoryDialog> createState() =>
      _CustomerVisitHistoryDialogState();
}

class _CustomerVisitHistoryDialogState
    extends State<_CustomerVisitHistoryDialog> {
  late final Future<QuerySnapshot<Map<String, dynamic>>> _history;
  String _savedNote = '';

  String get _noteStorageKey {
    final identity = widget.customerId?.isNotEmpty == true
        ? widget.customerId!
        : normalizeAlgerianPhone(widget.phone);
    return 'barberly_customer_note_v1_${widget.shopId}_$identity';
  }

  @override
  void initState() {
    super.initState();
    final reservations = FirebaseFirestore.instance
        .collection('shops')
        .doc(widget.shopId)
        .collection('reservations');
    final query = widget.customerId != null && widget.customerId!.isNotEmpty
        ? reservations.where('customerId', isEqualTo: widget.customerId)
        : reservations.where('customerPhone',
            isEqualTo: normalizeAlgerianPhone(widget.phone));
    _history = query.orderBy('createdAt', descending: true).limit(50).get();
    unawaited(_loadSavedNote());
  }

  Future<void> _loadSavedNote() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final note = preferences.getString(_noteStorageKey) ?? '';
      if (mounted) setState(() => _savedNote = note);
    } catch (_) {
      // Notes remain editable even if this device cannot read local storage.
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('ملف ${widget.customerName}'),
        content: SizedBox(
          width: 420,
          child: FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
            future: _history,
            builder: (context, snapshot) {
              if (snapshot.hasError && _savedNote.isEmpty) {
                return const Text('تعذر تحميل سجل الزيارات حالياً.');
              }
              if (!snapshot.hasData && _savedNote.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(22),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final docs = snapshot.data?.docs ?? [];
              final completed =
                  docs.where((doc) => doc.data()['status'] == 'completed').length;
              if (docs.isEmpty && _savedNote.isEmpty) {
                return const Text('لا توجد زيارات سابقة أو ملاحظات محفوظة لهذا الزبون.');
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_savedNote.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _darkModeEnabled
                            ? const Color(0xFF2A2118)
                            : const Color(0xFFFFF7E8),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _gold.withValues(alpha: .35)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text('ملاحظة الحلاق',
                              style: TextStyle(fontWeight: FontWeight.w900)),
                          const SizedBox(height: 5),
                          SelectableText(_savedNote),
                          const SizedBox(height: 4),
                          Text('محفوظة على هذا الجهاز',
                              style: TextStyle(color: _muted, fontSize: 10)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (docs.isEmpty)
                    const Text('لا توجد زيارات سابقة مسجلة.')
                  else ...[
                    Text('آخر ${docs.length} زيارة · $completed خدمة مكتملة',
                        style: TextStyle(
                            color: _muted, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 300,
                      child: ListView.separated(
                        itemCount: docs.length,
                        separatorBuilder: (_, __) => const Divider(height: 12),
                        itemBuilder: (context, index) {
                          final data = docs[index].data();
                          final createdAt = data['createdAt'];
                          final date = createdAt is Timestamp
                              ? MaterialLocalizations.of(context)
                                  .formatMediumDate(createdAt.toDate())
                              : 'تاريخ غير متاح';
                          return Row(
                            children: [
                              Expanded(child: Text(date)),
                              Text('دور ${data['queueNumber'] ?? '—'}'),
                              const SizedBox(width: 8),
                              _StatusPill(
                                  status: data['status'] as String? ?? ''),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await showDialog<void>(
                context: context,
                builder: (_) => _CustomerNoteDialog(
                  shopId: widget.shopId,
                  customerId: widget.customerId,
                  phone: widget.phone,
                ),
              );
              await _loadSavedNote();
            },
            icon: const Icon(Icons.edit_note_rounded),
            label: const Text('تعديل الملاحظة'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إغلاق'),
          ),
        ],
      );
}

class _CustomerNoteDialog extends StatefulWidget {
  const _CustomerNoteDialog({
    required this.shopId,
    required this.customerId,
    required this.phone,
  });

  final String shopId;
  final String? customerId;
  final String phone;

  @override
  State<_CustomerNoteDialog> createState() => _CustomerNoteDialogState();
}

class _CustomerNoteDialogState extends State<_CustomerNoteDialog> {
  late final TextEditingController _note = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  String get _storageKey {
    final identity = widget.customerId?.isNotEmpty == true
        ? widget.customerId!
        : normalizeAlgerianPhone(widget.phone);
    return 'barberly_customer_note_v1_${widget.shopId}_$identity';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (mounted) {
        setState(() {
          _note.text = preferences.getString(_storageKey) ?? '';
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'تعذر فتح الملاحظات المحفوظة على هذا الجهاز.';
        });
      }
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final preferences = await SharedPreferences.getInstance();
      final value = _note.text.trim();
      if (value.isEmpty) {
        await preferences.remove(_storageKey);
      } else {
        await preferences.setString(_storageKey, value);
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'تعذر حفظ الملاحظة. تحقق من مساحة الجهاز ثم أعد المحاولة.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('ملاحظة الزبون'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'تُحفظ هذه الملاحظة على هذا الهاتف فقط، ولا تُرفع إلى Firebase.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                enabled: !_loading && !_saving,
                minLines: 3,
                maxLines: 5,
                maxLength: 500,
                textDirection: TextDirection.rtl,
                decoration: const InputDecoration(
                  hintText: 'مثلاً: يفضّل تدريجاً منخفضاً...',
                  alignLabelWithHint: true,
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.red),
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: (_loading || _saving) ? null : _save,
            child: _saving
                ? const _ButtonLoader()
                : const Text('حفظ الملاحظة'),
          ),
        ],
      );
}

class _ShopSubscriptionNotice extends StatelessWidget {
  const _ShopSubscriptionNotice({required this.shop});
  final Map<String, dynamic> shop;

  @override
  Widget build(BuildContext context) {
    final status = shop['subscriptionStatus'] as String? ?? '';
    final explicitEnd = shop['trialEndsAt'] ?? shop['subscriptionEndsAt'];
    final startedAt = shop['trialStartedAt'];
    DateTime? end;
    if (explicitEnd is Timestamp) {
      end = explicitEnd.toDate();
    } else if (status == 'trial' && startedAt is Timestamp) {
      end = startedAt.toDate().add(const Duration(days: 14));
    }
    final active = isShopSubscriptionActive(shop);
    final trial = status == 'trial';
    final remaining = end == null ? null : end.difference(DateTime.now());
    final days = remaining == null ? null : (remaining.inHours / 24).ceil();
    final title = !active
        ? 'الاشتراك غير نشط'
        : trial
            ? 'فترة تجريبية مجانية'
            : 'الاشتراك نشط';
    final message = !active
        ? 'لا يمكن استقبال حجوزات جديدة. افتح لوحة المالك لتجديد الاشتراك أو مراجعة حالته.'
        : trial
            ? 'باقي ${days ?? '—'} يوم على نهاية التجربة المجانية.'
            : end == null
                ? 'اشتراكك نشط.'
                : 'الاشتراك صالح إلى ${MaterialLocalizations.of(context).formatMediumDate(end)}.';
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      color: active
          ? (dark ? const Color(0xFF2A2118) : const Color(0xFFF0F6E8))
          : (dark ? const Color(0xFF402B2A) : const Color(0xFFFFF0ED)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Icon(
            active ? Icons.workspace_premium_outlined : Icons.warning_amber_rounded,
            color: active
                ? (dark ? const Color(0xFFFFC66D) : const Color(0xFF285A4B))
                : const Color(0xFFFF8A80),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: _ink, fontWeight: FontWeight.w900)),
                const SizedBox(height: 3),
                Text(message, style: TextStyle(color: _muted, fontSize: 12, height: 1.5)),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _QueueTab extends StatelessWidget {
  const _QueueTab({required this.shopId, required this.shop});
  final String shopId;
  final Map<String, dynamic> shop;
  Future<void> _change(BuildContext context, String id, String status) async {
    HapticFeedback.selectionClick();
    try {
      await SparkBackend.transitionReservation(
        uid: FirebaseAuth.instance.currentUser!.uid,
        shopId: shopId,
        reservationId: id,
        nextStatus: status,
      );
    } catch (e) {
      if (context.mounted) _showMessage(context, _friendlyError(e));
    }
  }

  Future<void> _walkIn(BuildContext context) async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('إضافة زبون حاضر'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'اسم الزبون')),
                const SizedBox(height: 10),
                TextField(
                    controller: phone,
                    keyboardType: TextInputType.phone,
                    decoration:
                        const InputDecoration(labelText: 'الهاتف (اختياري)')),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('إلغاء')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('إضافة للطابور')),
              ],
            ));
    if (confirmed == true && name.text.trim().isNotEmpty) {
      if (phone.text.trim().isNotEmpty &&
          !_isValidAlgerianPhone(phone.text)) {
        if (context.mounted) {
          _showMessage(context, 'أدخل رقم هاتف جزائرياً صحيحاً أو اترك الحقل فارغاً.');
        }
        name.dispose();
        phone.dispose();
        return;
      }
      try {
        await SparkBackend.createWalkInReservation(
          uid: FirebaseAuth.instance.currentUser!.uid,
          shopId: shopId,
          customerName: name.text.trim(),
          customerPhone: phone.text.trim().isEmpty
              ? ''
              : normalizeAlgerianPhone(phone.text),
        );
      } catch (e) {
        if (context.mounted) _showMessage(context, _friendlyError(e));
      }
    }
    name.dispose();
    phone.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final subscriptionActive = isShopSubscriptionActive(shop);
    final open = shop['status'] == 'open' && subscriptionActive;
    final queue = FirebaseFirestore.instance
        .collection('shops')
        .doc(shopId)
        .collection('reservations')
        .where('status', whereIn: activeReservationStatuses)
        ;
    return ListView(padding: const EdgeInsets.all(18), children: [
      Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [Color(0xFF352719), Color(0xFF171719), Color(0xFF0B0B0D)],
          ),
          border: Border.all(color: const Color(0xFFFFB547).withValues(alpha: .45)),
        ),
        child: Row(children: [
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('BARBERLY • PRO WORKSPACE',
                style: TextStyle(color: Color(0xFFFFC66D),fontSize:10,fontWeight:FontWeight.w900,letterSpacing:1.1)),
              const SizedBox(height:6),
              Text(shop['name'] as String? ?? 'مساحة الحلاق',
                maxLines:1,overflow:TextOverflow.ellipsis,
                style: const TextStyle(color:Colors.white,fontSize:18,fontWeight:FontWeight.w900)),
              const SizedBox(height:4),
              const Text('كل أدوارك مرتّبة في مكان واحد',
                style:TextStyle(color:Color(0xFFD4C9B8),fontSize:11)),
            ],
          )),
          const SizedBox(width:12),
          Container(
            width:52,height:52,
            decoration:BoxDecoration(shape:BoxShape.circle,
              color:const Color(0xFFFFB547).withValues(alpha:.13),
              border:Border.all(color:const Color(0xFFFFB547).withValues(alpha:.65))),
            child:const Icon(Icons.content_cut_rounded,color:Color(0xFFFFC66D),size:27),
          ),
        ]),
      ),
      const BarberlyRemoteContentCard(audience: 'barbers'),
      _WelcomeCard(
          title: 'لوحة التحكم',
          subtitle: !subscriptionActive
              ? 'الاشتراك غير نشط؛ لا يمكن استقبال حجوزات جديدة'
              : open
                  ? 'المحل مفتوح ويستقبل الحجوزات'
                  : 'المحل متوقف مؤقتاً عن استقبال الحجوزات',
          status: !subscriptionActive ? 'الاشتراك منتهٍ' : open ? 'مفتوح' : 'مغلق',
          isOpen: open),
      if ((shop['subscriptionStatus'] as String? ?? '') != 'free')
        _ShopSubscriptionNotice(shop: shop),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(
            child: _MetricCard(
                value: (shop['queueCapacity'] ?? 25).toString(),
                label: 'سعة الطابور',
                icon: Icons.groups_2_outlined)),
        const SizedBox(width: 10),
        Expanded(
            child: _MetricCard(
                value: (shop['averageServiceMinutes'] ?? 20).toString(),
                label: 'دقيقة / خدمة',
                icon: Icons.schedule_rounded)),
      ]),
      const SizedBox(height: 18),
      Row(children: [
        Expanded(
            child: Text('قائمة الأدوار',
                style: Theme.of(context).textTheme.titleLarge)),
        TextButton.icon(
            onPressed: open ? () => _walkIn(context) : null,
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('زبون حاضر')),
      ]),
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: queue.snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError)
            return const _InfoCard(
                icon: Icons.error_outline,
                title: 'تعذر تحميل الطابور',
                body: 'تحقق من اتصال الإنترنت وصلاحيات المحل.');
          if (!snapshot.hasData)
            return const Padding(
                padding: EdgeInsets.all(25),
                child: Center(child: CircularProgressIndicator()));
          final docs = snapshot.data!.docs.toList()
            ..sort((a, b) => ((a.data()['queueNumber'] as num?) ?? 0)
                .compareTo((b.data()['queueNumber'] as num?) ?? 0));
          final waitingCount =
              docs.where((doc) => doc.data()['status'] == 'waiting').length;
          final calledCount =
              docs.where((doc) => doc.data()['status'] == 'called').length;
          final servingCount =
              docs.where((doc) => doc.data()['status'] == 'serving').length;
          final nextWaiting = docs.where(
            (doc) => doc.data()['status'] == 'waiting',
          );
          return Column(children: [
            Row(children: [
              Expanded(
                  child: _MetricCard(
                      value: waitingCount.toString(),
                      label: 'ينتظرون',
                      icon: Icons.hourglass_bottom_rounded)),
              const SizedBox(width: 7),
              Expanded(
                  child: _MetricCard(
                      value: calledCount.toString(),
                      label: 'تم نداؤهم',
                      icon: Icons.notifications_active_outlined)),
              const SizedBox(width: 7),
              Expanded(
                  child: _MetricCard(
                      value: servingCount.toString(),
                      label: 'قيد الخدمة',
                      icon: Icons.content_cut_rounded)),
            ]),
            if (waitingCount > 0) ...[
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(60),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: open
                      ? () => _change(context, nextWaiting.first.id, 'called')
                      : null,
                  icon: const Icon(Icons.notifications_active_rounded, size: 25),
                  label: const Text('نادِ الدور التالي'),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (docs.isEmpty)
              const Padding(
                  padding: EdgeInsets.only(top: 25),
                  child: _InfoCard(
                      icon: Icons.event_available_outlined,
                      title: 'الطابور فارغ',
                      body: 'ستظهر الحجوزات الجديدة هنا فور وصولها.'))
            else
              Column(children: docs.map((doc) {
            final data = doc.data();
            final status = data['status'] as String? ?? 'waiting';
            return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                  color: _cream,
                                  borderRadius: BorderRadius.circular(14)),
                              alignment: Alignment.center,
                              child: Text(
                                  (data['queueNumber'] ?? '—').toString(),
                                  style: TextStyle(
                                      fontSize: 19,
                                      color: _ink,
                                      fontWeight: FontWeight.w900))),
                          const SizedBox(width: 12),
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text(data['customerName'] as String? ?? 'زبون',
                                    style: TextStyle(
                                        color: _ink,
                                        fontWeight: FontWeight.w800)),
                                Text(
                                    data['source'] == 'walk_in'
                                        ? 'حضور مباشر'
                                        : 'حجز عبر التطبيق',
                                    style: TextStyle(
                                        fontSize: 11, color: _muted)),
                              ])),
                          _StatusPill(status: status),
                        ]),
                        const SizedBox(height: 12),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          if ((data['customerId'] is String &&
                                  (data['customerId'] as String).isNotEmpty) ||
                              _isValidAlgerianPhone(
                                  data['customerPhone'] as String? ?? ''))
                            _SmallAction(
                                label: 'ملف الزبون',
                                icon: Icons.history_rounded,
                                onPressed: () => _showCustomerVisitHistory(
                                    context, shopId, data)),
                          if (status == 'waiting')
                            _SmallAction(
                                label: 'نادِ الزبون',
                                icon: Icons.notifications_active_outlined,
                                onPressed: () =>
                                    _change(context, doc.id, 'called')),
                          if (status == 'called')
                            _SmallAction(
                                label: 'بدء الخدمة',
                                icon: Icons.play_arrow_rounded,
                                onPressed: () =>
                                    _change(context, doc.id, 'serving')),
                          if (status == 'serving')
                            _SmallAction(
                                label: 'إنهاء الخدمة',
                                icon: Icons.check_circle_outline,
                                onPressed: () =>
                                    _change(context, doc.id, 'completed')),
                          if (status == 'waiting' || status == 'called')
                            _SmallAction(
                                label: 'تخطي',
                                icon: Icons.skip_next_rounded,
                                onPressed: () =>
                                    _change(context, doc.id, 'skipped')),
                          if (status == 'waiting' || status == 'called')
                            _SmallAction(
                                label: 'إلغاء',
                                icon: Icons.close_rounded,
                                onPressed: () =>
                                    _change(context, doc.id, 'cancelled')),
                        ]),
                      ]),
                ));
          }).toList()),
          ]);
        },
      ),
    ]);
  }
}

class _BarberStatsTab extends StatelessWidget {
  const _BarberStatsTab({required this.shopId});
  final String shopId;

  DateTime? _dateOf(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  String _dateLabel(dynamic value) {
    final date = _dateOf(value);
    if (date == null) return '—';
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final query = FirebaseFirestore.instance
        .collection('shops')
        .doc(shopId)
        .collection('reservations')
        .orderBy('createdAt', descending: true)
        .limit(500);

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: query.snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _InfoPage(
            title: 'تعذر تحميل الإحصائيات',
            message: _friendlyError(snapshot.error!),
          );
        }
        if (!snapshot.hasData) return const _LoadingPage();

        final records = snapshot.data!.docs;
        final now = DateTime.now();
        final todayStart = DateTime(now.year, now.month, now.day);
        final weekStart = todayStart.subtract(const Duration(days: 6));
        final todayRecords = records.where((doc) {
          final created = _dateOf(doc.data()['createdAt']);
          return created != null && !created.isBefore(todayStart);
        }).toList();
        final weekRecords = records.where((doc) {
          final created = _dateOf(doc.data()['createdAt']);
          return created != null && !created.isBefore(weekStart);
        }).toList();
        final completedToday = records.where((doc) {
          final data = doc.data();
          final completedAt = _dateOf(data['completedAt']);
          return data['status'] == 'completed' &&
              completedAt != null &&
              !completedAt.isBefore(todayStart);
        }).length;
        final cancelledToday = records.where((doc) {
          final data = doc.data();
          final changedAt = _dateOf(data['updatedAt'] ?? data['createdAt']);
          return ['cancelled', 'skipped'].contains(data['status']) &&
              changedAt != null &&
              !changedAt.isBefore(todayStart);
        }).length;
        final activeNow = records
            .where((doc) => activeReservationStatuses.contains(doc.data()['status']))
            .length;
        final weeklyValues = List.generate(7, (index) {
          final day = weekStart.add(Duration(days: index));
          return weekRecords.where((doc) {
            final created = _dateOf(doc.data()['createdAt']);
            return created != null && created.year == day.year &&
                created.month == day.month && created.day == day.day;
          }).length;
        });
        const weekdayNames = ['اثن', 'ثلا', 'أرب', 'خمي', 'جمع', 'سبت', 'أحد'];
        final weeklyLabels = List.generate(7, (index) {
          final day = weekStart.add(Duration(days: index));
          return weekdayNames[day.weekday - 1];
        });
        final recentCompleted = sortCompletedReservationRecords(
          records.map((doc) => doc.data()),
        ).take(10).toList();

        return ListView(
          padding: const EdgeInsets.all(18),
          children: [
            _WelcomeCard(
              title: 'إحصائيات المحل',
              subtitle: 'ملخص نشاط محلك وحجوزاته دون مشاركة بياناته مع محلات أخرى.',
              status: 'آخر 7 أيام',
              isOpen: true,
            ),
            const SizedBox(height: 14),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: MediaQuery.sizeOf(context).width >= 600 ? 4 : 2,
              crossAxisSpacing: 9,
              mainAxisSpacing: 9,
              childAspectRatio: 1.5,
              children: [
                _MetricCard(
                  value: todayRecords.length.toString(),
                  label: 'حجوزات اليوم',
                  icon: Icons.today_rounded,
                ),
                _MetricCard(
                  value: completedToday.toString(),
                  label: 'خدمات مكتملة اليوم',
                  icon: Icons.check_circle_outline_rounded,
                ),
                _MetricCard(
                  value: cancelledToday.toString(),
                  label: 'ملغاة أو متخطاة',
                  icon: Icons.event_busy_rounded,
                ),
                _MetricCard(
                  value: activeNow.toString(),
                  label: 'في الطابور الآن',
                  icon: Icons.groups_rounded,
                ),
              ],
            ),
            const SizedBox(height: 14),
            _BarberWeeklyActivityChart(values: weeklyValues, labels: weeklyLabels),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(17),
                child: Row(
                  children: [
                    const Icon(Icons.date_range_rounded, color: _gold, size: 26),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'نشاط آخر 7 أيام',
                            style: TextStyle(fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${weekRecords.length} حجزاً خلال الفترة المعروضة',
                            style: TextStyle(color: _muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'أحدث الخدمات المكتملة',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 9),
            if (recentCompleted.isEmpty)
              const _InfoCard(
                icon: Icons.content_cut_outlined,
                title: 'لا توجد خدمات مكتملة بعد',
                body: 'ستظهر هنا أحدث الخدمات بعد إنهاء الأدوار.',
              )
            else
              for (final record in recentCompleted)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.person_outline_rounded),
                    ),
                    title: Text(
                      (record['customerName'] as String?)?.trim().isNotEmpty == true
                          ? record['customerName'] as String
                          : 'زبون',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      'الدور #${record['queueNumber'] ?? '—'} · ${_dateLabel(record['completedAt'] ?? record['createdAt'])}',
                    ),
                    trailing: const Icon(Icons.check_circle_rounded, color: Color(0xFF32966B)),
                  ),
                ),
          ],
        );
      },
    );
  }
}

class _BarberWeeklyActivityChart extends StatelessWidget {
  const _BarberWeeklyActivityChart({
    required this.values,
    required this.labels,
  });

  final List<int> values;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final peak = values.fold<int>(1, (best, value) => value > best ? value : best);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('الحجوزات حسب أيام الأسبوع',
                style: TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            SizedBox(
              height: 124,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var index = 0; index < values.length; index++)
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(values[index].toString(),
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Container(
                            height: values[index] == 0 ? 4 : 80 * values[index] / peak,
                            width: 18,
                            decoration: BoxDecoration(
                              color: _gold,
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(labels[index], style: const TextStyle(fontSize: 10)),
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

class _InvitationsTab extends StatefulWidget {
  const _InvitationsTab({required this.shopId, required this.shopName});
  final String shopId;
  final String shopName;
  @override
  State<_InvitationsTab> createState() => _InvitationsTabState();
}

class _InvitationsTabState extends State<_InvitationsTab> {
  String? _token;
  int? _expiresAt;
  int _serverOffsetMillis = 0;
  bool _busy = false;
  String? _error;
  Timer? _expiryTimer;

  @override
  void dispose() {
    _expiryTimer?.cancel();
    super.dispose();
  }

  Future<void> _generate() async {
    _expiryTimer?.cancel();
    setState(() {
      _busy = true;
      _error = null;
      _token = null;
      _expiresAt = null;
      _serverOffsetMillis = 0;
    });
    try {
      final result = await SparkBackend.createInvitation(
        uid: FirebaseAuth.instance.currentUser!.uid,
        shopId: widget.shopId,
        shopName: widget.shopName,
      );
      if (!mounted) return;
      final expiresAt = (result['expiresAtMillis'] as num?)?.toInt();
      final serverOffset =
          (result['serverOffsetMillis'] as num?)?.toInt() ?? 0;
      setState(() {
        _token = result['token'] as String?;
        _expiresAt = expiresAt;
        _serverOffsetMillis = serverOffset;
      });
      if (expiresAt != null) {
        final serverNow = DateTime.now().millisecondsSinceEpoch + serverOffset;
        _expiryTimer = Timer(
          invitationExpiryDelay(expiresAt, nowMillis: serverNow),
          () {
            if (mounted) setState(() {});
          },
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _token == null
        ? null
        : 'barberly://join?shopId=${widget.shopId}&token=$_token';
    final serverNow =
        DateTime.now().millisecondsSinceEpoch + _serverOffsetMillis;
    final expired = _expiresAt != null &&
        isInvitationExpired(_expiresAt!, nowMillis: serverNow);
    return ListView(padding: const EdgeInsets.all(20), children: [
      Text('دعوة زبون جديد', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      const Text(
          'أنشئ رمزاً خاصاً لمرة واحدة. لا تنشره على الإنترنت؛ أرسله فقط للزبون الذي تريد إضافته.'),
      const SizedBox(height: 20),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(children: [
                const Icon(Icons.qr_code_2_rounded, size: 46, color: _gold),
                const SizedBox(height: 12),
                Text('رمز دعوة آمن',
                    style: TextStyle(
                        color: _ink,
                        fontSize: 18,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 7),
                const Text('صالح لمدة 15 دقيقة ويُستخدم مرة واحدة فقط.',
                    textAlign: TextAlign.center),
                const SizedBox(height: 18),
                if (data != null && !expired) ...[
                  QrImageView(
                      data: data, size: 218, backgroundColor: Colors.white),
                  const SizedBox(height: 10),
                  Text(widget.shopName,
                      style: TextStyle(
                          color: _ink, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  const Text('اعرض الرمز للزبون لمسحه من تطبيق BARBERLY.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: data));
                      if (context.mounted)
                        _showMessage(context, 'تم نسخ رابط الدعوة.');
                    },
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('نسخ رابط الدعوة'),
                  ),
                ] else if (expired) ...[
                  const _InfoCard(
                      icon: Icons.timer_off_outlined,
                      title: 'انتهت صلاحية الرمز',
                      body: 'أنشئ رمزاً جديداً قبل دعوة الزبون.'),
                ] else ...[
                  Icon(Icons.qr_code_2_outlined, size: 78, color: _line),
                  const SizedBox(height: 8),
                  const Text('لم يتم إنشاء رمز بعد.'),
                ],
                const SizedBox(height: 16),
                FilledButton(
                    onPressed: _busy ? null : _generate,
                    child: _busy
                        ? const _ButtonLoader()
                        : Text(_token == null || expired
                            ? 'إنشاء رمز دعوة'
                            : 'إنشاء دعوة أخرى')),
                if (_error != null)
                  Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_error!,
                          style: const TextStyle(color: Colors.red))),
              ]))),
    ]);
  }
}

class _ShopSettingsTab extends StatefulWidget {
  const _ShopSettingsTab({required this.shopId, required this.shop});
  final String shopId;
  final Map<String, dynamic> shop;
  @override
  State<_ShopSettingsTab> createState() => _ShopSettingsTabState();
}

class _ShopSettingsTabState extends State<_ShopSettingsTab> {
  late final TextEditingController _duration = TextEditingController(
      text: ((widget.shop['averageServiceMinutes'] as num?)?.toInt() ?? 20).toString());
  bool _savingDuration = false;

  @override
  void dispose() {
    _duration.dispose();
    super.dispose();
  }

  Future<void> _saveDuration() async {
    final minutes = int.tryParse(_duration.text.trim());
    if (minutes == null || minutes < 5 || minutes > 120) {
      _showMessage(context, 'أدخل مدة صحيحة بين 5 و120 دقيقة.');
      return;
    }
    setState(() => _savingDuration = true);
    try {
      await SparkBackend.setAverageServiceMinutes(
        uid: FirebaseAuth.instance.currentUser!.uid,
        shopId: widget.shopId,
        minutes: minutes,
      );
      if (mounted) _showMessage(context, 'تم تحديث مدة الحلاقة، وسيُعاد حساب انتظار الزبائن.');
    } catch (e) {
      if (mounted) _showMessage(context, _friendlyError(e));
    } finally {
      if (mounted) setState(() => _savingDuration = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final open = widget.shop['status'] == 'open';
    return ListView(padding: const EdgeInsets.all(20), children: [
      Text('إعدادات المحل', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 16),
      _InfoCard(
          icon: Icons.storefront_outlined,
          title: widget.shop['name'] as String? ?? 'محل الحلاقة',
          body: widget.shop['city'] as String? ?? '—'),
      const SizedBox(height: 12),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(children: [
                Icon(open ? Icons.store_mall_directory_outlined : Icons.pause_circle_outline,
                    color: _gold, size: 28),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(open ? 'المحل مفتوح' : 'المحل مغلق',
                      style: TextStyle(color: _ink, fontWeight: FontWeight.w800)),
                  const Text('التحكم في استقبال الحجوزات الجديدة',
                      style: TextStyle(fontSize: 12)),
                ])),
                Switch(
                  value: open,
                  activeThumbColor: _gold,
                  onChanged: (value) async {
                    try {
                      await SparkBackend.setShopStatus(
                        uid: FirebaseAuth.instance.currentUser!.uid,
                        shopId: widget.shopId,
                        status: value ? 'open' : 'closed',
                      );
                    } catch (e) {
                      if (context.mounted) _showMessage(context, _friendlyError(e));
                    }
                  },
                ),
              ]))),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.timer_outlined, color: _gold),
              SizedBox(width: 9),
              Text('مدة الحلاقة المتوسطة',
                  style: TextStyle(color: _ink, fontWeight: FontWeight.w800)),
            ]),
            const SizedBox(height: 8),
            const Text('هذه المدة تُستخدم لحساب وقت انتظار الزبائن.',
                style: TextStyle(fontSize: 12)),
            const SizedBox(height: 12),
            TextField(
              controller: _duration,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'المدة بالدقائق',
                suffixText: 'دقيقة',
                prefixIcon: Icon(Icons.schedule_rounded),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _savingDuration ? null : _saveDuration,
              child: _savingDuration ? const _ButtonLoader() : const Text('حفظ مدة الحلاقة'),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      const _InfoCard(
          icon: Icons.lock_outline,
          title: 'خصوصية المحل',
          body: 'لا يظهر محلك في دليل عام. لا يستطيع الزبائن الانضمام إلا باستخدام دعوة صالحة تصدرها أنت.'),
      const SizedBox(height: 18),
      const BarberlyUpdateCard(appId: 'barber'),
    ]);
  }
}

class _CustomerQueuePosition extends StatelessWidget {
  const _CustomerQueuePosition({
    required this.shopId,
    required this.queueNumber,
    required this.serviceMinutes,
    required this.status,
  });
  final String shopId;
  final int queueNumber;
  final int serviceMinutes;
  final String status;

  @override
  Widget build(BuildContext context) {
    final publicQueue = FirebaseFirestore.instance
        .collection('shops')
        .doc(shopId)
        .collection('publicQueue')
        .where('status', whereIn: activeReservationStatuses)
        ;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: publicQueue.snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        final ahead = countQueueEntriesAhead(
          snapshot.data!.docs.map((doc) => doc.data()),
          queueNumber,
        );
        final estimate = ahead * serviceMinutes;
        return Column(children: [
          Row(children: [
            Expanded(child: _Metric(
              value: ahead.toString(),
              label: 'زبائن قبلك',
            )),
            Expanded(child: _Metric(
              value: '$estimate د',
              label: 'الانتظار المتوقع',
            )),
          ]),
          const SizedBox(height: 12),
          _QueueCountdown(
            estimatedMinutes: estimate,
            active: status == 'waiting',
          ),
        ]);
      },
    );
  }
}

class _QueueCountdown extends StatefulWidget {
  const _QueueCountdown({required this.estimatedMinutes, required this.active});
  final int estimatedMinutes;
  final bool active;
  @override
  State<_QueueCountdown> createState() => _QueueCountdownState();
}

class _QueueCountdownState extends State<_QueueCountdown> {
  Timer? _ticker;
  late DateTime _finishAt;

  @override
  void initState() {
    super.initState();
    _reset();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  void _reset() {
    _finishAt = DateTime.now().add(Duration(minutes: widget.estimatedMinutes));
  }

  @override
  void didUpdateWidget(covariant _QueueCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.estimatedMinutes != widget.estimatedMinutes ||
        oldWidget.active != widget.active) {
      _reset();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) {
      return Text(
        widget.estimatedMinutes == 0 ? 'دورك وصل، الحلاق يناديك!' : 'تحديث وقت الانتظار حسب حالة الطابور',
        style: TextStyle(color: _muted, fontSize: 12, fontWeight: FontWeight.w700),
      );
    }
    final seconds = _finishAt.difference(DateTime.now()).inSeconds;
    final remaining = seconds > 0 ? seconds : 0;
    final minutesText = (remaining ~/ 60).toString().padLeft(2, '0');
    final secondsText = (remaining % 60).toString().padLeft(2, '0');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF332D22)
            : const Color(0xFFF8F1E3),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: _gold.withValues(alpha: 0.45)),
      ),
      child: Column(children: [
        Text('الوقت المتبقي تقريباً', style: TextStyle(color: _muted, fontSize: 12)),
        const SizedBox(height: 5),
        Text('$minutesText:$secondsText',
          style: TextStyle(color: _ink, fontSize: 30, fontWeight: FontWeight.w900)),
      ]),
    );
  }
}

class _WelcomeCard extends StatelessWidget {
  const _WelcomeCard({
    required this.title,
    required this.subtitle,
    required this.status,
    required this.isOpen,
  });
  final String title;
  final String subtitle;
  final String status;
  final bool isOpen;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(22, 21, 22, 23),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(28),
      gradient: LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: Theme.of(context).brightness == Brightness.dark
            ? const [Color(0xFF342419), Color(0xFF191311), Color(0xFF0B0B0D)]
            : const [Color(0xFF214F43), Color(0xFF102A25), Color(0xFF0D201D)],
      ),
      boxShadow: [
        BoxShadow(
          color: (Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFFFFB547)
                  : const Color(0xFF173D35))
              .withValues(alpha: .12),
          blurRadius: 24,
          offset: const Offset(0, 12),
        ),
      ],
    ),
    child: Stack(
      children: [
        Positioned(
          left: -30,
          bottom: -55,
          child: Container(
            width: 150,
            height: 150,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.07), width: 22),
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: const Icon(Icons.content_cut_rounded, color: _gold, size: 22),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isOpen ? const Color(0x263FE28A) : Colors.white.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: isOpen ? const Color(0x665FE6A1) : Colors.white24),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: isOpen ? const Color(0xFF78E6A8) : Colors.white54,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(status, style: TextStyle(
                        color: isOpen ? const Color(0xFFB8F4CF) : Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      )),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 23),
            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900, height: 1.2)),
            const SizedBox(height: 7),
            Text(subtitle, style: const TextStyle(color: Color(0xFFC4D4CD), fontSize: 12, height: 1.5)),
            const SizedBox(height: 17),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(color: _gold, borderRadius: BorderRadius.circular(8)),
            ),
          ],
        ),
      ],
    ),
  );
}

class _Metric extends StatelessWidget {
  const _Metric({required this.value, required this.label});
  final String value;
  final String label;
  @override
  Widget build(BuildContext context) => Column(children: [
        Text(value,
            style: TextStyle(
                color: _ink, fontWeight: FontWeight.w900, fontSize: 20)),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(fontSize: 11, color: _muted)),
      ]);
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.value, required this.label, required this.icon});
  final String value;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 15),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(21),
      border: Border.all(color: _line),
    ),
    child: Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: Theme.of(context).colorScheme.primary, size: 21),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(value, style: TextStyle(
                  color: _ink, fontSize: 21, fontWeight: FontWeight.w900, height: 1.1,
                )),
              ),
              const SizedBox(height: 4),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: _muted, fontSize: 10, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ],
    ),
  );
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});
  final String status;
  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'called' => const Color(0xFFB7791F),
      'serving' || 'completed' => const Color(0xFF247A52),
      'cancelled' => const Color(0xFFB54747),
      'skipped' => const Color(0xFF718096),
      _ => const Color(0xFF315D4F),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Text(_statusLabel(status), style: TextStyle(
        color: color, fontSize: 11, fontWeight: FontWeight.w900,
      )),
    );
  }
}

class _SmallAction extends StatelessWidget {
  const _SmallAction(
      {required this.label, required this.icon, required this.onPressed});
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 16),
        label: Text(label, style: const TextStyle(fontSize: 11)),
        style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 38),
            padding: const EdgeInsets.symmetric(horizontal: 10)),
      );
}

class _ButtonLoader extends StatelessWidget {
  const _ButtonLoader();
  @override
  Widget build(BuildContext context) => const SizedBox(
      width: 20,
      height: 20,
      child: CircularProgressIndicator(strokeWidth: 2, color: _gold));
}

class _LoadingPage extends StatelessWidget {
  const _LoadingPage();
  @override
  Widget build(BuildContext context) => const Scaffold(
      body: Center(child: CircularProgressIndicator(color: _gold)));
}

void _showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

String _friendlyError(Object error) {
  if (error is StateError) return error.message.toString();
  if (error is FirebaseException) {
    switch (error.code) {
      case 'unauthenticated':
        return 'انتهت جلسة الدخول. أعد تسجيل الدخول.';
      case 'permission-denied':
        return error.message ?? 'ما عندكش صلاحية لتنفيذ هاذ العملية.';
      case 'failed-precondition':
        return error.message ?? 'لا يمكن تنفيذ العملية في الحالة الحالية.';
      case 'resource-exhausted':
        return error.message ?? 'وصل المحل إلى الحد الأقصى للطابور.';
      case 'not-found':
        return error.message ?? 'لم يتم العثور على البيانات المطلوبة.';
      default:
        return error.message ?? 'تعذر الاتصال بالخادم.';
    }
  }
  if (error is FirebaseAuthException)
    return error.message ??
        'تعذر إكمال تسجيل الدخول أو التحقق من البريد الإلكتروني.';
  return error.toString().replaceFirst('Exception: ', '');
}

String _statusLabel(String status) => switch (status) {
      'called' => 'تم النداء',
      'serving' => 'قيد الخدمة',
      'completed' => 'مكتمل',
      'cancelled' => 'ملغى',
      'skipped' => 'تم التخطي',
      _ => 'بانتظار الدور',
    };
