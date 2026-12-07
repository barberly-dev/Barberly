/// Maps Algerian phone numbers to internal Firebase Email/Password identities.
/// The reserved .invalid domain is never shown as a contact email.
const String barberlyPhoneAuthDomain = 'phone.barberly.invalid';

String _normalizePhoneForAuth(String input) {
  var value = input.trim().replaceAll(RegExp(r'[\s().-]'), '');
  if (value.startsWith('00')) value = '+' + value.substring(2);
  if (value.startsWith('+')) return value;
  if (value.startsWith('213')) return '+' + value;
  if (value.startsWith('0')) value = value.substring(1);
  return '+213' + value;
}

bool _isValidPhoneForAuth(String input) =>
    RegExp(r'^\+213[0-9]{9}$').hasMatch(_normalizePhoneForAuth(input));

bool _isValidEmailForAuth(String input) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(input.trim());

bool isValidBarberlyLoginIdentifier(String input) =>
    _isValidPhoneForAuth(input) || _isValidEmailForAuth(input);

String barberlyAuthEmailForIdentifier(String input) {
  final value = input.trim();
  if (!_isValidPhoneForAuth(value)) return value.toLowerCase();
  final digits = _normalizePhoneForAuth(value).replaceAll(RegExp(r'[^0-9]'), '');
  return 'phone_' + digits + '@' + barberlyPhoneAuthDomain;
}

bool isBarberlyPhonePasswordEmail(String? email) =>
    email != null &&
    RegExp(r'^phone_213[0-9]{9}@phone\.barberly\.invalid$')
        .hasMatch(email.trim().toLowerCase());
