import 'package:flutter_test/flutter_test.dart';
import 'package:ot_diary/utils/ot_cache_codec.dart';

void main() {
  group('OtCacheCodec.decodeHours', () {
    test('decodes Firebase maps and numeric string values', () {
      expect(
        OtCacheCodec.decodeHours({'1': 3, '2': '4.5'}, year: 2026, month: 11),
        {1: 3.0, 2: 4.5},
      );
    });

    test('decodes Firebase lists using one-based day numbers', () {
      expect(
        OtCacheCodec.decodeHours([null, 2, 3.5], year: 2026, month: 11),
        {2: 2.0, 3: 3.5},
      );
    });

    test('rejects invalid days, hours and non-finite values', () {
      expect(
        OtCacheCodec.decodeHours(
          {'0': 3, '1': -1, '2': 25, '3': 'NaN', '4': 'Infinity', '32': 2},
          year: 2026,
          month: 11,
        ),
        isEmpty,
      );
    });

    test('uses the actual month length and safe fallback range', () {
      expect(
        OtCacheCodec.decodeHours({'29': 3, '30': 4}, year: 2024, month: 2),
        {29: 3.0},
      );
      expect(OtCacheCodec.decodeHours({'31': 3}), {31: 3.0});
      expect(OtCacheCodec.decodeHours({'32': 3}), isEmpty);
    });
  });

  test('encodes day keys as strings for Firebase compatibility', () {
    expect(OtCacheCodec.encodeHours({1: 2.5, 12: 4}), {
      '1': 2.5,
      '12': 4.0,
    });
  });
}
