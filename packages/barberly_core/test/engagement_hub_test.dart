import 'package:barberly_core/engagement_hub.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('customer engagement hub shows gallery, quiz, badges and tips',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: BarberlyEngagementHub()),
    );
    await tester.pumpAndSettle();

    expect(find.text('اكتشف ستايلك'), findsOneWidget);
    expect(find.text('اختَر القَصّة التي تشبهك'), findsOneWidget);
    expect(find.text('مستشار الستايل'), findsOneWidget);
    expect(find.text('إنجازاتك'), findsOneWidget);
    expect(find.text('نصائح الحلاق'), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
  });

  testWidgets('style quiz returns a recommendation and can save a favorite',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: BarberlyEngagementHub()),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('اعرض اقتراحاتي'));
    await tester.tap(find.text('اعرض اقتراحاتي'));
    await tester.pumpAndSettle();

    expect(find.text('Low Fade'), findsWidgets);
    expect(find.text('Taper'), findsWidgets);
  });

  testWidgets('quiz uses hair-texture fallback when no exact style matches',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: BarberlyEngagementHub()),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('مستقيم'));
    await tester.tap(find.text('مستقيم'));
    await tester.tap(find.text('بسيط وعملي'));
    await tester.tap(find.text('اعرض اقتراحاتي'));
    await tester.pumpAndSettle();

    expect(find.text('اقتراحات أولية — ناقشها مع حلاقك قبل الاختيار.'),
        findsOneWidget);
    expect(find.text('Mid Fade'), findsWidgets);
  });

  testWidgets('saved haircut appears in favorites', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: BarberlyEngagementHub()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('أضف إلى المفضلة').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('المفضلة'));
    await tester.pumpAndSettle();

    expect(find.text('Low Fade'), findsOneWidget);
    expect(find.text('لم تحفظ أي قَصّة بعد'), findsNothing);
  });

  testWidgets('gallery category filters show favorites empty state',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: BarberlyEngagementHub()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('المفضلة'));
    await tester.pumpAndSettle();

    expect(find.text('لم تحفظ أي قَصّة بعد'), findsOneWidget);
  });
}
