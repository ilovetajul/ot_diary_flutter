import 'package:flutter_test/flutter_test.dart';
import 'package:ot_diary/services/extra_tools.dart';

void main() {
  test('validates daily overtime and numeric Firebase list keys', () {
    expect(ExtraTools.validHours(double.nan), isFalse);
    expect(ExtraTools.validHours(double.infinity), isFalse);
    expect(ExtraTools.validHours(-0.01), isFalse);
    expect(ExtraTools.validHours(25), isFalse);
    expect(ExtraTools.validHours(0), isTrue);
    expect(ExtraTools.validHours(24), isTrue);
    expect(ExtraTools.validHours(3.5), isTrue);
    expect(ExtraTools.decodeDays([null, 3, 5.5, null], '2026_11'), {'1': 3.0, '2': 5.5});
    expect(ExtraTools.decodeDays({'29': 4, '30': 3}, '2024_02'), {'29': 4.0});
  });
  test('validates holiday dates including leap years and duplicate input', () {
    expect(ExtraTools.validHolidayDate('2026_11_30'), isTrue);
    expect(ExtraTools.validHolidayDate('2024_02_29'), isTrue);
    expect(ExtraTools.validHolidayDate('2025_02_29'), isFalse);
    expect(ExtraTools.validHolidayDate('2026_13_01'), isFalse);
    expect(ExtraTools.validHolidayDate('2026_04_31'), isFalse);
    expect(ExtraTools.validHolidayDate('2026_11_00'), isFalse);
    expect(
      ExtraTools.uniqueValidHolidayDates([
        '2026_11_30',
        '2026_11_30',
        '2024_02_29',
        '2025_02_29',
        '2026_04_31',
      ]),
      ['2024_02_29', '2026_11_30'],
    );
  });
  test('rejects foreign or malformed backups before restore', () {
    final good = <String, dynamic>{'format': 'ot-diary-backup-v1', 'uid': 'user1', 'ot': {'2026_11': {'1': 3.5}}};
    expect(ExtraTools.validatedBackup(good, 'user1')['2026_11'], {'1': 3.5});
    expect(() => ExtraTools.validatedBackup(good, 'user2'), throwsFormatException);
    expect(() => ExtraTools.validatedBackup({...good, 'ot': {'2026_02': {'30': 3}}}, 'user1'), throwsFormatException);
    expect(() => ExtraTools.validatedBackup({...good, 'ot': {'2026_11': {'1': -5}}}, 'user1'), throwsFormatException);
  });
  test('backup completeness requires a valid cloud profile and OT shape', () {
    final profile = <String, dynamic>{
      'name': 'Test User',
      'email': 'test@example.com',
      'basic': 12000,
      'allowance': 1000,
      'rate': 60,
    };
    expect(ExtraTools.isCompleteCloudSnapshot(null), isFalse);
    expect(ExtraTools.isCompleteCloudSnapshot(<String, dynamic>{}), isFalse);
    expect(ExtraTools.isCompleteCloudSnapshot({'profile': profile}), isTrue);
    expect(
      ExtraTools.isCompleteCloudSnapshot({
        'profile': profile,
        'ot': {'2024_02': {'29': 3.5}},
      }),
      isTrue,
    );
    expect(
      ExtraTools.isCompleteCloudSnapshot({
        'profile': profile,
        'ot': {'2024_02': {'30': 3.5}},
      }),
      isFalse,
    );
    expect(
      ExtraTools.isCompleteCloudSnapshot({
        'profile': {...profile, 'rate': double.nan},
        'ot': <String, dynamic>{},
      }),
      isFalse,
    );
  });
  test('cloud completeness checks target and holiday settings', () {
    final profile = <String, dynamic>{
      'name': 'Test User',
      'email': 'test@example.com',
      'basic': 12000,
      'allowance': 1000,
      'rate': 60,
    };
    expect(
      ExtraTools.isCompleteCloudSnapshot({
        'profile': profile,
        'ot': <String, dynamic>{},
        'settings': {
          'monthlyTargets': {'2026_11': 120},
          'holidays': {
            '2026_11': {'2026_11_30': true},
          },
        },
      }),
      isTrue,
    );
    expect(
      ExtraTools.isCompleteCloudSnapshot({
        'profile': profile,
        'ot': <String, dynamic>{},
        'settings': {'monthlyTargets': {'2026_11': double.nan}},
      }),
      isFalse,
    );
  });
  test('backup accepts UID-owned set-if-absent profile field restore', () {
    final backup = <String, dynamic>{
      'format': 'ot-diary-backup-v1',
      'uid': 'user1',
      'ot': <String, dynamic>{},
      'pendingOperations': [
        {
          'path': 'users/user1/profile/rate',
          'operation': 'setIfAbsent',
          'value': 60,
        },
      ],
    };
    expect(() => ExtraTools.validatedBackup(backup, 'user1'), returnsNormally);
  });
  test('backup accepts UID-owned set-if-absent OT restore operations', () {
    final backup = <String, dynamic>{
      'format': 'ot-diary-backup-v1',
      'uid': 'user1',
      'ot': <String, dynamic>{},
      'pendingOperations': [
        {
          'path': 'users/user1/ot/2026_11/3',
          'operation': 'setIfAbsent',
          'value': 4.5,
        },
      ],
    };
    expect(() => ExtraTools.validatedBackup(backup, 'user1'), returnsNormally);
  });
  test('backup rejects pending operation metadata from another UID', () {
    final backup = <String, dynamic>{
      'format': 'ot-diary-backup-v1',
      'uid': 'user1',
      'ot': <String, dynamic>{},
      'pendingOperations': [
        {'path': 'users/user2/ot/2026_11/1', 'operation': 'set', 'value': 2},
      ],
    };
    expect(() => ExtraTools.validatedBackup(backup, 'user1'), throwsFormatException);
  });
  test('rejects malformed queued settings before backup restore', () {
    Map<String, dynamic> backupWith(Map<String, dynamic> operation) => {
      'format': 'ot-diary-backup-v1',
      'uid': 'user1',
      'ot': <String, dynamic>{},
      'pendingOperations': [operation],
    };

    expect(
      () => ExtraTools.validatedBackup(
        backupWith({
          'path': 'users/user1/settings/monthlyTargets/2026_11',
          'operation': 'update',
          'value': 120,
        }),
        'user1',
      ),
      throwsFormatException,
    );
    expect(
      () => ExtraTools.validatedBackup(
        backupWith({
          'path': 'users/user1/settings/monthlyTargets/2026_11',
          'operation': 'set',
          'value': double.nan,
        }),
        'user1',
      ),
      throwsFormatException,
    );
    expect(
      () => ExtraTools.validatedBackup(
        backupWith({
          'path': 'users/user1/settings/holidays/2026_11/2026_12_25',
          'operation': 'set',
          'value': true,
        }),
        'user1',
      ),
      throwsFormatException,
    );
  });

  test('CSV covers the entire month and calculates estimated OT', () {
    final csv = ExtraTools.csv(2026, 11, {1: 3.5}, 60);
    expect(csv.startsWith('\uFEFFDate,OT Hours,Estimated OT BDT'), isTrue);
    expect(csv, contains('2026-11-01,3.50,210.00'));
    expect(csv, contains('2026-11-30,0.00,0.00'));
    expect(csv, isNot(contains('2026-11-31')));
  });

  test('monthly target resolution distinguishes missing from unavailable cloud data', () {
    expect(
      ExtraTools.resolveTargetReadValue(
        cloudReadable: true,
        cloudExists: true,
        cloudValue: 180,
        cachedValue: 120,
      ),
      180,
    );
    expect(
      ExtraTools.resolveTargetReadValue(
        cloudReadable: true,
        cloudExists: false,
        cachedValue: 150,
      ),
      150,
    );
    expect(
      ExtraTools.resolveTargetReadValue(
        cloudReadable: true,
        cloudExists: false,
      ),
      120,
    );
    expect(
      ExtraTools.resolveTargetReadValue(
        cloudReadable: false,
        cloudExists: false,
        cachedValue: 90,
      ),
      90,
    );
    expect(
      () => ExtraTools.resolveTargetReadValue(
        cloudReadable: false,
        cloudExists: false,
      ),
      throwsStateError,
    );
    expect(
      () => ExtraTools.resolveTargetReadValue(
        cloudReadable: true,
        cloudExists: true,
        cloudValue: double.nan,
      ),
      throwsFormatException,
    );
  });
}
