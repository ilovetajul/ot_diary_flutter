import 'package:flutter_test/flutter_test.dart';
import 'package:ot_diary/utils/ot_backup_merger.dart';

void main() {
  group('OtBackupMerger', () {
    test('cloud values win while local cache fills missing days', () {
      final result = OtBackupMerger.merge(
        cloudOt: {
          '2026_12': {'1': 2.0, '2': 3.0},
          '2026_02': {'29': 5.0},
        },
        localOt: {
          '2026_12': {'1': 8.0, '3': 4.0},
          '2026_11': {'4': 6.0},
        },
        pendingQueue: {},
        userId: 'user-a',
      );

      expect(result, {
        '2026_12': {'1': 2.0, '2': 3.0, '3': 4.0},
        '2026_11': {'4': 6.0},
        '2026_02': {'29': 5.0},
      });
    });

    test('offline local cache is used when cloud data is unavailable', () {
      final result = OtBackupMerger.merge(
        cloudOt: null,
        localOt: {
          '2026_11': {'1': 2.5},
          '2026_12': {'4': 6.0},
        },
        pendingQueue: {},
        userId: 'user-a',
      );

      expect(result, {
        '2026_11': {'1': 2.5},
        '2026_12': {'4': 6.0},
      });
    });

    test('pending edits and deletions override cloud and local data', () {
      final result = OtBackupMerger.merge(
        cloudOt: {
          '2026_12': {'1': 2.0, '2': 3.0, '3': 4.0},
        },
        localOt: {
          '2026_12': {'1': 8.0, '2': 3.0, '3': 4.0, '4': 5.0},
        },
        pendingQueue: {
          'users/user-a/ot/2026_12/1': {
            'operation': 'set',
            'value': 8.0,
          },
          'users/user-a/ot/2026_12/2': {
            'operation': 'remove',
            'value': null,
          },
          'users/user-b/ot/2026_12/9': {
            'operation': 'set',
            'value': 9.0,
          },
        },
        userId: 'user-a',
      );

      expect(result, {
        '2026_12': {'1': 8.0, '3': 4.0, '4': 5.0},
      });
    });

    test('setIfAbsent fills a missing day but never overwrites cloud data', () {
      final result = OtBackupMerger.merge(
        cloudOt: {
          '2026_12': {'1': 6.5},
        },
        localOt: {},
        pendingQueue: {
          'users/user-a/ot/2026_12/1': {
            'operation': 'setIfAbsent',
            'value': 4.0,
          },
          'users/user-a/ot/2026_12/2': {
            'operation': 'setIfAbsent',
            'value': 5.0,
          },
        },
        userId: 'user-a',
      );

      expect(result, {
        '2026_12': {'1': 6.5, '2': 5.0},
      });
    });

    test('month-level pending deletion removes that month', () {
      final result = OtBackupMerger.merge(
        cloudOt: {
          '2026_11': {'1': 2.0},
          '2026_12': {'2': 3.0},
        },
        localOt: {},
        pendingQueue: {
          'users/user-a/ot/2026_11': {
            'operation': 'remove',
            'value': null,
          },
        },
        userId: 'user-a',
      );

      expect(result, {
        '2026_12': {'2': 3.0},
      });
    });

    test('rejects malformed pending values and ignores invalid dates', () {
      expect(
        () => OtBackupMerger.merge(
          cloudOt: {},
          localOt: {},
          pendingQueue: {
            'users/user-a/ot/2026_12/1': {
              'operation': 'set',
              'value': double.nan,
            },
          },
          userId: 'user-a',
        ),
        throwsFormatException,
      );

      final result = OtBackupMerger.merge(
        cloudOt: {
          '2026_13': {'1': 2.0},
          '2026_02': {'30': 3.0},
        },
        localOt: {},
        pendingQueue: {
          'users/user-a/ot/2026_02/30': {
            'operation': 'set',
            'value': 4.0,
          },
        },
        userId: 'user-a',
      );

      expect(result, isEmpty);
    });
  });
}
