import 'package:flutter_test/flutter_test.dart';
import 'package:barberly_core/auth_identity.dart';

void main() {
  group('BARBERLY email-or-phone sign-in identifiers', () {
    test('normalizes Algerian local mobile numbers consistently', () {
      expect(barberlyAuthEmailForIdentifier('055 12-34-567'),
          'phone_213551234567@phone.barberly.invalid');
      expect(barberlyAuthEmailForIdentifier('+213551234567'),
          'phone_213551234567@phone.barberly.invalid');
    });
    test('keeps ordinary emails as case-insensitive sign-in identifiers', () {
      expect(isValidBarberlyLoginIdentifier('Owner@Example.com'), isTrue);
      expect(barberlyAuthEmailForIdentifier('Owner@Example.com'),
          'owner@example.com');
    });
    test('rejects malformed emails and non-Algerian phone numbers', () {
      expect(isValidBarberlyLoginIdentifier('not-an-email'), isFalse);
      expect(isValidBarberlyLoginIdentifier('05512345'), isFalse);
      expect(isValidBarberlyLoginIdentifier('+33123456789'), isFalse);
    });
    test('recognizes internal phone aliases without matching real emails', () {
      expect(isBarberlyPhonePasswordEmail(
          'phone_213551234567@phone.barberly.invalid'), isTrue);
      expect(isBarberlyPhonePasswordEmail('person@example.com'), isFalse);
    });
  });
}
