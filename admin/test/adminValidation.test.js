import test from 'node:test';
import assert from 'node:assert/strict';
import { isValidAlgerianPhone } from '../src/adminValidation.js';

test('accepts a valid Algerian international phone number', () => {
  assert.equal(isValidAlgerianPhone('+213551234567'), true);
});

test('trims surrounding whitespace before validating', () => {
  assert.equal(isValidAlgerianPhone('  +213551234567  '), true);
});

test('rejects local-format and incorrectly sized phone numbers', () => {
  assert.equal(isValidAlgerianPhone('0551234567'), false);
  assert.equal(isValidAlgerianPhone('+21355123456'), false);
  assert.equal(isValidAlgerianPhone('+2135512345678'), false);
});

test('rejects blank and non-string values safely', () => {
  assert.equal(isValidAlgerianPhone(''), false);
  assert.equal(isValidAlgerianPhone(null), false);
  assert.equal(isValidAlgerianPhone(undefined), false);
});
