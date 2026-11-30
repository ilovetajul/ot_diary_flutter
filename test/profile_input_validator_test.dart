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
  });
}
