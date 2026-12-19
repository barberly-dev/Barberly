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
}
