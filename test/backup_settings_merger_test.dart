import 'package:flutter_test/flutter_test.dart';
import 'package:ot_diary/utils/backup_settings_merger.dart';

void main() {
  group('BackupSettingsMerger', () {
    test('setIfAbsent preserves cloud profile fields and fills missing fields', () {
      final result = BackupSettingsMerger.merge(
        userId: 'user-a',
        profile: {'name': 'Cloud Name', 'rate': 60.0},
        cloudTargets: {},
        cloudHolidays: {},
        cloudHolidayTombstones: {},
        pendingQueue: {
          'users/user-a/profile/name': {
            'operation': 'setIfAbsent',
            'value': 'Backup Name',
          },
          'users/user-a/profile/rate': {
            'operation': 'setIfAbsent',
            'value': 90.0,
          },
          'users/user-a/profile/email': {
            'operation': 'setIfAbsent',
            'value': 'backup@example.com',
          },
        },
      );

      expect(result.profile, {
        'name': 'Cloud Name',
        'rate': 60.0,
        'email': 'backup@example.com',
      });
    });

    test('explicit profile update and removal retain their queue semantics', () {
      final result = BackupSettingsMerger.merge(
        userId: 'user-a',
        profile: {'name': 'Old Name', 'idNo': 'A-1'},
        cloudTargets: {},
        cloudHolidays: {},
        cloudHolidayTombstones: {},
        pendingQueue: {
          'users/user-a/profile': {
            'operation': 'update',
            'value': {'name': 'New Name', 'rate': 75.0},
          },
          'users/user-a/profile/idNo': {
            'operation': 'remove',
            'value': null,
          },
        },
      );

      expect(result.profile, {'name': 'New Name', 'rate': 75.0});
    });

    test('target setIfAbsent preserves cloud values while explicit set wins', () {
      final result = BackupSettingsMerger.merge(
        userId: 'user-a',
        profile: null,
        cloudTargets: {'2026_12': 120.0, '2026_11': 90.0},
        cloudHolidays: {},
        cloudHolidayTombstones: {},
        pendingQueue: {
          'users/user-a/settings/monthlyTargets/2026_12': {
            'operation': 'setIfAbsent',
            'value': 150.0,
          },
          'users/user-a/settings/monthlyTargets/2026_10': {
            'operation': 'setIfAbsent',
            'value': 80.0,
          },
          'users/user-a/settings/monthlyTargets/2026_11': {
            'operation': 'set',
            'value': 100.0,
          },
          'users/user-a/settings/monthlyTargets/2026_09': {
            'operation': 'remove',
            'value': null,
          },
        },
      );

      expect(result.targets, {
        '2026_12': 120.0,
        '2026_11': 100.0,
        '2026_10': 80.0,
      });
    });

    test('holiday setIfAbsent cannot resurrect a cloud deletion tombstone', () {
      final result = BackupSettingsMerger.merge(
        userId: 'user-a',
        profile: null,
        cloudTargets: {},
        cloudHolidays: {'2026_12_25'},
        cloudHolidayTombstones: {'2026_12_26'},
        pendingQueue: {
          'users/user-a/settings/holidays/2026_12/2026_12_25': {
            'operation': 'setIfAbsent',
            'value': true,
          },
          'users/user-a/settings/holidays/2026_12/2026_12_26': {
            'operation': 'setIfAbsent',
            'value': true,
          },
          'users/user-a/settings/holidays/2026_12/2026_12_27': {
            'operation': 'setIfAbsent',
            'value': true,
          },
        },
      );

      expect(result.holidays, {'2026_12_25', '2026_12_27'});
      expect(result.holidayTombstones, {'2026_12_26'});
    });

    test('explicit holiday set may restore a tombstoned date; remove wins', () {
      final result = BackupSettingsMerger.merge(
        userId: 'user-a',
        profile: null,
        cloudTargets: {},
        cloudHolidays: {'2026_12_25'},
        cloudHolidayTombstones: {'2026_12_26'},
        pendingQueue: {
          'users/user-a/settings/holidays/2026_12/2026_12_26': {
            'operation': 'set',
            'value': true,
          },
          'users/user-a/settings/holidays/2026_12/2026_12_25': {
            'operation': 'remove',
            'value': null,
          },
        },
      );

      expect(result.holidays, {'2026_12_26'});
      expect(result.holidayTombstones, {'2026_12_25'});
    });

  test('exposes target deletions so stale local cache cannot resurrect them', () {
    final result = BackupSettingsMerger.merge(
      userId: 'user-a',
      profile: null,
      cloudTargets: {'2026_12': 120.0},
      cloudHolidays: {},
      cloudHolidayTombstones: {},
      pendingQueue: {
        'users/user-a/settings/monthlyTargets/2026_12': {
          'operation': 'remove',
          'value': null,
        },
      },
    );

    expect(result.targets, isEmpty);
    expect(result.removedTargets, {'2026_12'});
  });
  });
}
