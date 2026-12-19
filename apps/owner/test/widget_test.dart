import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:barberly_owner/main.dart';

void main() {
  test('owner status labels are localized', () {
    expect(statusLabel('waiting'), 'في الانتظار');
    expect(statusLabel('completed'), 'مكتمل');
    expect(statusLabel('suspended'), 'معلّق');
  });

  test('subscription plan labels are localized', () {
    expect(statusLabel('monthly'), 'شهري');
    expect(statusLabel('yearly'), 'سنوي');
    expect(statusLabel('free'), 'مجاني');
  });
  test('owner light and dark themes expose distinct brightness and surfaces', () {
    final light = ownerTheme();
    final dark = ownerTheme(dark: true);

    expect(light.brightness, Brightness.light);
    expect(dark.brightness, Brightness.dark);
    expect(light.scaffoldBackgroundColor, isNot(dark.scaffoldBackgroundColor));
    expect(light.colorScheme.surface, isNot(dark.colorScheme.surface));
  });

  test('owner dark theme follows the BARBERLY black and gold identity', () {
    final dark = ownerTheme(dark: true);

    expect(dark.scaffoldBackgroundColor, const Color(0xFF0B0B0D));
    expect(dark.colorScheme.primary, const Color(0xFFFFB547));
    expect(dark.colorScheme.secondary, const Color(0xFFFFD166));
  });
}
