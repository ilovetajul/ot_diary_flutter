import 'package:flutter_test/flutter_test.dart';
import 'package:ot_diary/utils/ot_restore_reconciler.dart';

void main() {
  group('OtRestoreReconciler', () {
    test('adopts existing cloud value while cache still matches backup value', () {
      expect(
        OtRestoreReconciler.shouldAdoptCloudValue(
          cachedValue: 4.0,
          queuedValue: 4,
          cloudValue: 6.5,
        ),
        isTrue,
      );
    });

    test('does not replace a newer local edit', () {
      expect(
        OtRestoreReconciler.shouldAdoptCloudValue(
          cachedValue: 7.0,
          queuedValue: 4.0,
          cloudValue: 6.5,
        ),
        isFalse,
      );
    });

    test('does not infer cloud state when the transaction has no value', () {
      expect(
        OtRestoreReconciler.shouldAdoptCloudValue(
          cachedValue: 4.0,
          queuedValue: 4.0,
          cloudValue: null,
        ),
        isFalse,
      );
    });

    test('rejects invalid or out-of-range values', () {
      for (final invalid in <Object?>[
        double.nan,
        double.infinity,
        -1,
        0,
        24.1,
        'not-a-number',
      ]) {
        expect(
          OtRestoreReconciler.shouldAdoptCloudValue(
            cachedValue: 4.0,
            queuedValue: 4.0,
            cloudValue: invalid,
          ),
          isFalse,
        );
      }
    });
  });
}
