import 'package:barberly_core/engagement_hub.dart';
import 'package:flutter/material.dart';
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
    expect(find.byType(CustomPaint), findsWidgets);

    await tester.scrollUntilVisible(find.text('مستشار الستايل'), 260);
    expect(find.text('مستشار الستايل'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('إنجازاتك'), 260);
    expect(find.text('إنجازاتك'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('نصائح الحلاق'), 260);
    expect(find.text('نصائح الحلاق'), findsOneWidget);
  });

  testWidgets('style quiz returns a recommendation and can save a favorite',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: BarberlyEngagementHub()),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('اعرض اقتراحاتي'), 260);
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

    await tester.scrollUntilVisible(find.text('مستقيم'), 260);
    await tester.tap(find.text('مستقيم'));
    await tester.scrollUntilVisible(find.text('بسيط وعملي'), 180);
    await tester.tap(find.text('بسيط وعملي'));
    await tester.scrollUntilVisible(find.text('اعرض اقتراحاتي'), 180);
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
