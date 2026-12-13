import 'package:flutter_test/flutter_test.dart';
import 'package:ot_diary/utils/profile_input_validator.dart';

void main() {
  group('ProfileInputValidator.parseNonNegativeFinite', () {
    test('accepts zero, integer and decimal values', () {
      expect(ProfileInputValidator.parseNonNegativeFinite('0'), 0);
      expect(ProfileInputValidator.parseNonNegativeFinite('12000'), 12000);
      expect(ProfileInputValidator.parseNonNegativeFinite('3.75'), 3.75);
      expect(ProfileInputValidator.parseNonNegativeFinite('  2.5 '), 2.5);
    });

    test('rejects empty, non-numeric, negative and non-finite values', () {
      expect(ProfileInputValidator.parseNonNegativeFinite(''), isNull);
      expect(ProfileInputValidator.parseNonNegativeFinite('abc'), isNull);
      expect(ProfileInputValidator.parseNonNegativeFinite('-1'), isNull);
      expect(ProfileInputValidator.parseNonNegativeFinite('NaN'), isNull);
      expect(ProfileInputValidator.parseNonNegativeFinite('Infinity'), isNull);
    });

    test('enforces numeric ceilings shared with Firebase Rules', () {
      expect(ProfileInputValidator.parseNonNegativeFinite('100000000', max: ProfileInputValidator.maxBasicSalary), 100000000);
      expect(ProfileInputValidator.parseNonNegativeFinite('100000001', max: ProfileInputValidator.maxBasicSalary), isNull);
      expect(ProfileInputValidator.parseNonNegativeFinite('1000000', max: ProfileInputValidator.maxOtRate), 1000000);
      expect(ProfileInputValidator.parseNonNegativeFinite('1000001', max: ProfileInputValidator.maxOtRate), isNull);
    });
    test('validates profile text lengths shared with Firebase Rules', () {
      expect(ProfileInputValidator.isValidName('A' * 100), isTrue);
      expect(ProfileInputValidator.isValidName('A' * 101), isFalse);
      expect(ProfileInputValidator.isValidName('  '), isFalse);
      expect(ProfileInputValidator.isValidId('I' * 101), isFalse);
      expect(ProfileInputValidator.isValidEmail('user@example.com'), isTrue);
      expect(ProfileInputValidator.isValidEmail('a' * 253 + '@x'), isFalse);
    });
  });
}
