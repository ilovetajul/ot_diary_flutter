import 'package:flutter_test/flutter_test.dart';
import 'package:ot_diary/utils/settings_restore_reconciler.dart';

void main() {
  group('SettingsRestoreReconciler', () {
    test('adopts an existing cloud target when the cache still matches queue', () {
      expect(
        SettingsRestoreReconciler.authoritativeTargetValue(
          cachedValue: 120,
          queuedValue: 120.0,
          cloudValue: 150,
        ),
        150.0,
      );
    });

    test('preserves a newer local target edit', () {
      expect(
        SettingsRestoreReconciler.authoritativeTargetValue(
          cachedValue: 180,
          queuedValue: 120,
          cloudValue: 150,
        ),
        isNull,
      );
    });

    test('rejects invalid target values', () {
      for (final value in [0, -1, 745, double.nan, double.infinity, 'invalid']) {
        expect(
          SettingsRestoreReconciler.authoritativeTargetValue(
            cachedValue: 120,
            queuedValue: 120,
            cloudValue: value,
          ),
          isNull,
        );
      }
    });

    test('removes a restored holiday when cloud has a deletion tombstone', () {
      expect(
        SettingsRestoreReconciler.shouldRemoveHoliday(
          localContains: true,
          queuedValue: true,
          cloudValue: false,
        ),
        isTrue,
      );
    });

    test('does not change a locally removed holiday', () {
      expect(
        SettingsRestoreReconciler.shouldRemoveHoliday(
          localContains: false,
          queuedValue: true,
          cloudValue: false,
        ),
        isFalse,
      );
    });

    test('keeps a holiday already active in cloud', () {
      expect(
        SettingsRestoreReconciler.shouldRemoveHoliday(
          localContains: true,
          queuedValue: true,
          cloudValue: true,
        ),
        isFalse,
      );
    });
  });
}
