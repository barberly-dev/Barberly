export function isValidAlgerianPhone(value) {
  const phone = String(value ?? '').trim();
  return /^\+213[0-9]{9}$/.test(phone);
}
