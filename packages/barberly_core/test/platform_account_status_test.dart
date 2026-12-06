import 'package:barberly_core/barberly_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isPlatformAccountSuspended', () {
    test('treats missing and active status as usable accounts', () {
      expect(isPlatformAccountSuspended({}), isFalse);
      expect(
        isPlatformAccountSuspended({'platformStatus': 'active'}),
        isFalse,
      );
    });

    test('recognizes the platform suspension status', () {
      expect(
        isPlatformAccountSuspended({'platformStatus': 'suspended'}),
        isTrue,
      );
    });

    test('does not suspend accounts for unknown status values', () {
      expect(
        isPlatformAccountSuspended({'platformStatus': 'pending'}),
        isFalse,
      );
    });
  });
}
