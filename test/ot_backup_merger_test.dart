import 'package:flutter_test/flutter_test.dart';
import 'package:ot_diary/utils/ot_backup_merger.dart';

void main() {
  group('OtBackupMerger', () {
    test('uses cloud data as authoritative and overlays pending edits', () {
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
        cloudReadSucceeded: true,
      );

      expect(result, {
        '2026_12': {'1': 8.0, '3': 4.0},
      });
    });

    test('falls back to local cache when cloud is unavailable', () {
      final result = OtBackupMerger.merge(
        cloudOt: null,
        localOt: {
          '2026_11': {'1': 2.5},
          '2026_12': {'4': 6.0},
        },
        pendingQueue: {
          'users/user-a/ot/2026_12/4': {
            'operation': 'remove',
            'value': null,
          },
          'users/user-a/ot/2026_12/5': {
            'operation': 'set',
            'value': 7.5,
          },
        },
        userId: 'user-a',
        cloudReadSucceeded: false,
      );

      expect(result, {
        '2026_11': {'1': 2.5},
        '2026_12': {'5': 7.5},
      });
    });

    test('does not export malformed operations or invalid hours', () {
      final result = OtBackupMerger.merge(
        cloudOt: {},
        localOt: {},
        pendingQueue: {
          'users/user-a/ot/2026_12/1': {
            'operation': 'set',
            'value': double.nan,
          },
          'users/user-a/ot/2026_12/2': {
            'operation': 'set',
            'value': 25,
          },
          'users/user-a/ot/2026_12/3': 'malformed',
          'users/user-a/ot/2026_12/32': {
            'operation': 'set',
            'value': 2,
          },
        },
        userId: 'user-a',
        cloudReadSucceeded: true,
      );

      expect(result, isEmpty);
    });

    test('ignores paths outside OT month/day entries', () {
      final result = OtBackupMerger.merge(
        cloudOt: {},
        localOt: {},
        pendingQueue: {
          'users/user-a/profile': {
            'operation': 'set',
            'value': {'name': 'Example'},
          },
          'users/user-a/ot/2026_12': {
            'operation': 'remove',
            'value': null,
          },
        },
        userId: 'user-a',
        cloudReadSucceeded: true,
      );

      expect(result, isEmpty);
    });
  });
}
