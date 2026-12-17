import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ot_diary/firebase_options.dart';
import 'package:ot_diary/models/user_profile.dart';
import 'package:ot_diary/services/database_service.dart';
import 'package:ot_diary/services/extra_tools.dart';
import 'package:ot_diary/services/registration_recovery_service.dart';

Future<void> _waitUntil(
  Future<bool> Function() condition,
  String description,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  while (DateTime.now().isBefore(deadline)) {
    if (await condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 150));
  }
  fail('Timed out waiting for $description');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late FirebaseDatabase database;
  late SharedPreferences preferences;
  late String userId;

  setUpAll(() async {
    const projectId = 'demo-otdiary';
    final configured = DefaultFirebaseOptions.android;
    await Firebase.initializeApp(
      options: FirebaseOptions(
        apiKey: configured.apiKey,
        appId: configured.appId,
        messagingSenderId: configured.messagingSenderId,
        projectId: projectId,
        databaseURL: 'https://$projectId-default-rtdb.firebaseio.com',
        storageBucket: '$projectId.appspot.com',
      ),
    );

    await FirebaseAuth.instance.useAuthEmulator('127.0.0.1', 9099);
    database = FirebaseDatabase.instance;
    database.useDatabaseEmulator('127.0.0.1', 9000);
    FirebaseStorage.instance.useStorageEmulator('127.0.0.1', 9199);

    await FirebaseAuth.instance.signInAnonymously();
    userId = FirebaseAuth.instance.currentUser!.uid;

    preferences = await SharedPreferences.getInstance();
    await preferences.clear();

    await DatabaseService.initialize();
    await _waitUntil(
      () async => DatabaseService.isOnline,
      'Realtime Database emulator connection',
    );
  });

  tearDownAll(() async {
    database.goOnline();
    await FirebaseAuth.instance.signOut();
  });

  testWidgets('recovers a missing profile for the signed-in UID',
      (tester) async {
    final profile = UserProfile(
      name: 'Recovered User',
      idNo: 'RECOVER-01',
      basic: 12000,
      allowance: 1500,
      rate: 75,
      email: 'recovered@example.test',
    );

    await DatabaseService.recoverMissingProfile(profile);

    final cloud = await database.ref('users/$userId/profile').get();
    expect(cloud.exists, isTrue);
    expect((cloud.value as Map)['name'], 'Recovered User');
    expect((cloud.value as Map)['rate'], 75);

    final cachedRaw = preferences.getString('profile_$userId');
    expect(cachedRaw, isNotNull);
    expect((jsonDecode(cachedRaw!) as Map)['idNo'], 'RECOVER-01');
  });

  testWidgets('does not overwrite an existing cloud profile during recovery',
      (tester) async {
    final profileRef = database.ref('users/$userId/profile');
    await profileRef.set({
      'name': 'Existing Cloud User',
      'idNo': 'EXISTING-01',
      'basic': 10000,
      'allowance': 1000,
      'rate': 50,
      'email': 'existing@example.test',
    });

    final replacement = UserProfile(
      name: 'Replacement User',
      idNo: 'REPLACE-01',
      basic: 20000,
      allowance: 2000,
      rate: 100,
      email: 'replacement@example.test',
    );

    await expectLater(
      DatabaseService.recoverMissingProfile(replacement),
      throwsA(isA<StateError>()),
    );

    final cloud = await profileRef.get();
    expect((cloud.value as Map)['name'], 'Existing Cloud User');
    expect((cloud.value as Map)['rate'], 50);
  });

  testWidgets('saves an OT day locally and synchronizes it to Firebase',
      (tester) async {
    final dayRef = database.ref('users/$userId/ot/2026_12/1');

    await DatabaseService.saveOTDay(2026, 12, 1, 3.5);

    await _waitUntil(() async {
      final snapshot = await dayRef.get();
      final pending = await DatabaseService.hasPendingChanges();
      return snapshot.value == 3.5 && !pending;
    }, 'online OT write and pending queue cleanup');

    expect((await dayRef.get()).value, 3.5);
    expect(
      await DatabaseService.getMonthData(2026, 12),
      containsPair(1, 3.5),
    );
  });

  testWidgets('keeps an offline OT edit locally and syncs after reconnect',
      (tester) async {
    database.goOffline();
    await _waitUntil(
      () async => !DatabaseService.isOnline,
      'Realtime Database offline state',
    );

    await DatabaseService.saveOTDay(2026, 12, 2, 4.25);

    expect(await DatabaseService.hasPendingChanges(), isTrue);
    expect(
      await DatabaseService.getMonthData(2026, 12),
      containsPair(2, 4.25),
    );

    final dayRef = database.ref('users/$userId/ot/2026_12/2');
    database.goOnline();
    await _waitUntil(
      () async => DatabaseService.isOnline,
      'Realtime Database reconnection',
    );
    await _waitUntil(() async {
      final snapshot = await dayRef.get();
      final pending = await DatabaseService.hasPendingChanges();
      return snapshot.value == 4.25 && !pending;
    }, 'offline OT write synchronization');

    expect((await dayRef.get()).value, 4.25);
  });

  testWidgets('reconciles local restore cache when an existing cloud OT wins',
      (tester) async {
    final cloudDayRef = database.ref('users/$userId/ot/2026_12/3');
    await cloudDayRef.set(6.5);

    // Remove the month cache so the backup restore is the first local value
    // for this day. The cloud already contains a different authoritative value.
    await preferences.remove('ot_${userId}_2026_12');

    database.goOffline();
    await _waitUntil(
      () async => !DatabaseService.isOnline,
      'Realtime Database offline state before restore',
    );

    final outcome = await DatabaseService.queueRestoreMissingOTDay(
      2026,
      12,
      3,
      4.0,
    );
    expect(outcome.restored, isTrue);
    expect(outcome.queued, isTrue);
    expect(await DatabaseService.hasPendingChanges(), isTrue);

    database.goOnline();
    await _waitUntil(
      () async => DatabaseService.isOnline,
      'Realtime Database reconnection after restore',
    );
    await _waitUntil(() async {
      final cloud = await cloudDayRef.get();
      final pending = await DatabaseService.hasPendingChanges();
      return cloud.value == 6.5 && !pending;
    }, 'cloud-wins restore reconciliation');

    final cachedRaw = preferences.getString('ot_${userId}_2026_12');
    expect(cachedRaw, isNotNull);
    final cached = jsonDecode(cachedRaw!) as Map;
    expect(cached['3'], 6.5);
    expect((await cloudDayRef.get()).value, 6.5);
  });

  testWidgets('backup state waits for atomic local setting and queue commit',
      (tester) async {
    database.goOffline();
    await _waitUntil(
      () async => !DatabaseService.isOnline,
      'Realtime Database offline state before atomic snapshot test',
    );

    const month = '2026_12';
    final path = 'users/$userId/settings/monthlyTargets/$month';
    final localKey = 'ot_target_${userId}_$month';
    final enteredMutation = Completer<void>();
    final releaseMutation = Completer<void>();

    final write = DatabaseService.queueUserSetting(
      path,
      localMutation: (prefs) async {
        final saved = await prefs.setDouble(localKey, 155);
        expect(saved, isTrue);
        enteredMutation.complete();
        await releaseMutation.future;
        return 155;
      },
    );
    try {
      await enteredMutation.future;

      var snapshotFinished = false;
      final snapshotFuture = DatabaseService.localBackupState(userId: userId)
          .then((state) {
        snapshotFinished = true;
        return state;
      });
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(snapshotFinished, isFalse);

      releaseMutation.complete();
      await write;
      final state = await snapshotFuture;
      final local = state['preferences'] as Map;
      final queue = state['pendingQueue'] as Map;
      expect(local[localKey], 155.0);
      expect((queue[path] as Map)['value'], 155);
    } finally {
      if (!releaseMutation.isCompleted) releaseMutation.complete();
      database.goOnline();
      await _waitUntil(
        () async => DatabaseService.isOnline,
        'Realtime Database reconnection after atomic snapshot test',
      );
    }
    await _waitUntil(
      () async => !await DatabaseService.hasPendingChanges(),
      'atomic snapshot test queue synchronization',
    );
  });

  testWidgets('exports offline cache and queued changes in a safe backup',
      (tester) async {
    final monthRef = database.ref('users/$userId/ot/2026_12');
    await monthRef.set({'4': 2.0, '5': 3.0});
    expect(
      await DatabaseService.getMonthData(2026, 12),
      containsPair(4, 2.0),
    );

    await preferences.setString(
      'profile_$userId',
      jsonEncode({
        'name': 'Integration User',
        'idNo': 'TEST-01',
        'basic': 1000,
        'allowance': 200,
        'rate': 10,
        'email': 'integration@example.com',
        'password': 'must-not-export',
        'refreshToken': 'must-not-export',
      }),
    );

    database.goOffline();
    await _waitUntil(
      () async => !DatabaseService.isOnline,
      'Realtime Database offline state before backup',
    );

    await DatabaseService.saveOTDay(2026, 12, 4, 7.5);
    await DatabaseService.saveOTDay(2026, 12, 5, 0);
    await ExtraTools.setTarget(2026, 12, 130);
    await ExtraTools.toggleHoliday(2026, 12, 25);

    final backup = await ExtraTools.snapshot();
    expect(backup['complete'], isFalse);
    expect(backup['status'], 'PARTIAL');

    final profile = backup['profile'] as Map;
    expect(profile['name'], 'Integration User');
    expect(profile.containsKey('password'), isFalse);
    expect(profile.containsKey('refreshToken'), isFalse);
    expect(() => ExtraTools.validatedBackup(backup, userId), returnsNormally);

    final ot = backup['ot'] as Map;
    final month = ot['2026_12'] as Map;
    expect(month['4'], 7.5);
    expect(month.containsKey('5'), isFalse);
    expect((backup['targets'] as Map)['2026_12'], 130.0);
    expect((backup['holidays'] as List), contains('2026_12_25'));

    final pending = (backup['pendingOperations'] as List)
        .cast<Map<String, dynamic>>();
    final pendingPaths = pending.map((item) => item['path']).toSet();
    expect(pendingPaths, contains('users/$userId/ot/2026_12/4'));
    expect(pendingPaths, contains('users/$userId/ot/2026_12/5'));
    expect(
      pendingPaths,
      contains('users/$userId/settings/monthlyTargets/2026_12'),
    );
    expect(
      pendingPaths,
      contains('users/$userId/settings/holidays/2026_12/2026_12_25'),
    );

    database.goOnline();
    await _waitUntil(
      () async => DatabaseService.isOnline,
      'Realtime Database reconnection after backup',
    );
    await _waitUntil(() async {
      final dayFour = await database.ref('users/$userId/ot/2026_12/4').get();
      final dayFive = await database.ref('users/$userId/ot/2026_12/5').get();
      final target = await database
          .ref('users/$userId/settings/monthlyTargets/2026_12')
          .get();
      final holiday = await database
          .ref('users/$userId/settings/holidays/2026_12/2026_12_25')
          .get();
      final pendingChanges = await DatabaseService.hasPendingChanges();
      return dayFour.value == 7.5 &&
          !dayFive.exists &&
          target.value == 130 &&
          holiday.value == true &&
          !pendingChanges;
    }, 'all backup-test pending operations to synchronize');
  });

  testWidgets('reconciles restored profile cache when an existing cloud value wins',
      (tester) async {
    final cloudRate = database.ref('users/$userId/profile/rate');
    await cloudRate.set(60);
    await preferences.setString(
      'profile_$userId',
      jsonEncode({
        'name': 'Profile Restore User',
        'idNo': 'PROFILE-01',
        'basic': 1000,
        'allowance': 200,
        'rate': 70.0,
        'email': 'profile-restore@example.com',
      }),
    );

    database.goOffline();
    await _waitUntil(
      () async => !DatabaseService.isOnline,
      'Realtime Database offline state before profile restore',
    );

    final outcome = await DatabaseService.queueRestoreProfileField('rate', 70.0);
    expect(outcome.queued, isTrue);
    expect(outcome.alreadyPresent, isTrue);
    expect(await DatabaseService.hasPendingChanges(), isTrue);

    database.goOnline();
    await _waitUntil(
      () async => DatabaseService.isOnline,
      'Realtime Database reconnection after profile restore',
    );
    await _waitUntil(() async {
      final cloud = await cloudRate.get();
      final pending = await DatabaseService.hasPendingChanges();
      final raw = preferences.getString('profile_$userId');
      if (raw == null) return false;
      final cached = jsonDecode(raw) as Map;
      return cloud.value == 60 && !pending && cached['rate'] == 60;
    }, 'cloud-wins profile restore reconciliation');

    expect((await cloudRate.get()).value, 60);
    final cached = jsonDecode(preferences.getString('profile_$userId')!) as Map;
    expect(cached['rate'], 60);
  });

  testWidgets(
      'restores missing backup data and reconciles authoritative cloud values',
      (tester) async {
    // Each integration test shares one emulator UID. Remove profile data left by
    // earlier recovery tests so this restore test starts from its own fixture.
    await database.ref('users/$userId/profile').remove();
    await preferences.remove('profile_$userId');

    final cloudOt = database.ref('users/$userId/ot/2027_01/11');
    final cloudTarget = database
        .ref('users/$userId/settings/monthlyTargets/2027_01');
    final cloudHolidayTombstone = database
        .ref('users/$userId/settings/holidays/2027_01/2027_01_26');
    final cloudName = database.ref('users/$userId/profile/name');
    final cloudRate = database.ref('users/$userId/profile/rate');

    await cloudOt.set(6.5);
    await cloudTarget.set(150);
    await cloudHolidayTombstone.set(false);
    await cloudName.set('Cloud Name');
    await cloudRate.set(80);

    await preferences.setString(
      'ot_${userId}_2027_01',
      jsonEncode({'11': 3.0}),
    );
    await preferences.setDouble('ot_target_${userId}_2027_01', 120);
    await preferences.setStringList(
      'ot_holidays_$userId',
      ['2027_01_26'],
    );
    await preferences.setString(
      'profile_$userId',
      jsonEncode({'name': 'Stale Name', 'rate': 70.0}),
    );

    final backup = <String, dynamic>{
      'format': 'ot-diary-backup-v1',
      'uid': userId,
      'complete': false,
      'status': 'PARTIAL',
      'profile': {
        'name': 'Backup Name',
        'idNo': 'RESTORE-01',
        'basic': 12000,
        'allowance': 1000,
        'rate': 60,
        'email': 'restore@example.test',
      },
      'ot': {
        '2027_01': {'10': 2.5, '11': 3.5},
      },
      'targets': {
        '2027_01': 100,
        '2027_02': 130,
      },
      'holidays': ['2027_01_25', '2027_01_26'],
      'pendingOperations': <Map<String, dynamic>>[],
    };

    final summary = await ExtraTools.restoreMissing(backup);
    expect(summary.otRecords, 1);
    expect(summary.targets, greaterThanOrEqualTo(1));
    expect(summary.holidays, 1);
    expect(summary.profileFields, greaterThanOrEqualTo(1));

    await _waitUntil(
      () async => !await DatabaseService.hasPendingChanges(),
      'full backup restore queue synchronization',
    );

    final restoredMonth = await DatabaseService.getMonthData(2027, 1);
    expect(restoredMonth, containsPair(10, 2.5));
    expect(restoredMonth, containsPair(11, 6.5));
    expect(preferences.getDouble('ot_target_${userId}_2027_01'), 150);
    expect(preferences.getDouble('ot_target_${userId}_2027_02'), 130);

    final cachedProfile =
        jsonDecode(preferences.getString('profile_$userId')!) as Map;
    expect(cachedProfile['name'], 'Cloud Name');
    expect(cachedProfile['rate'], 80);
    expect(cachedProfile['idNo'], 'RESTORE-01');
    expect(cachedProfile['basic'], 12000);
    expect(cachedProfile['allowance'], 1000);
    expect(cachedProfile['email'], 'restore@example.test');

    final holidays = preferences.getStringList('ot_holidays_$userId')!;
    expect(holidays, contains('2027_01_25'));
    expect(holidays, isNot(contains('2027_01_26')));

    expect((await database.ref('users/$userId/ot/2027_01/10').get()).value, 2.5);
    expect((await cloudOt.get()).value, 6.5);
    expect((await cloudTarget.get()).value, 150);
    expect(
      (await database
              .ref('users/$userId/settings/monthlyTargets/2027_02')
              .get())
          .value,
      130,
    );
    expect(
      (await database
              .ref('users/$userId/settings/holidays/2027_01/2027_01_25')
              .get())
          .value,
      true,
    );
    expect((await cloudHolidayTombstone.get()).value, false);
    expect((await cloudName.get()).value, 'Cloud Name');
    expect((await cloudRate.get()).value, 80);

    // A retry after a completed restore must be safe and must not duplicate
    // OT records or recreate cloud values that already exist.
    final retrySummary = await ExtraTools.restoreMissing(backup);
    expect(retrySummary.otRecords, 0);
    expect(retrySummary.pendingSync, isFalse);
    expect((await cloudOt.get()).value, 6.5);
    expect((await cloudTarget.get()).value, 150);
    expect((await cloudHolidayTombstone.get()).value, false);
  });

  testWidgets(
      'resumes a partially applied cloud restore without overwriting committed records',
      (tester) async {
    const year = 2028;
    const month = 1;
    final committedDay = database.ref('users/$userId/ot/2028_01/1');
    final missingDay = database.ref('users/$userId/ot/2028_01/2');

    // Model an earlier restore attempt that committed its first cloud record
    // before the app stopped. The retry receives the original full backup.
    await committedDay.set(2.75);
    await preferences.remove('ot_${userId}_2028_01');

    final backup = <String, dynamic>{
      'format': 'ot-diary-backup-v1',
      'uid': userId,
      'complete': false,
      'status': 'PARTIAL',
      'profile': <String, dynamic>{},
      'ot': {
        '2028_01': {'1': 2.75, '2': 4.5},
      },
      'targets': <String, dynamic>{},
      'holidays': <String>[],
      'pendingOperations': <Map<String, dynamic>>[],
    };

    final resumed = await ExtraTools.restoreMissing(
      backup,
      restoreTargets: false,
      restoreHolidays: false,
      restoreProfile: false,
    );

    expect(resumed.otRecords, 1);
    expect(resumed.alreadyPresent, 1);
    expect(resumed.pendingSync, isFalse);
    expect((await committedDay.get()).value, 2.75);
    expect((await missingDay.get()).value, 4.5);

    final cached = await DatabaseService.getMonthData(year, month);
    expect(cached, containsPair(1, 2.75));
    expect(cached, containsPair(2, 4.5));

    // Replaying the same backup after the partial retry is fully safe.
    final retry = await ExtraTools.restoreMissing(
      backup,
      restoreTargets: false,
      restoreHolidays: false,
      restoreProfile: false,
    );
    expect(retry.otRecords, 0);
    expect(retry.alreadyPresent, 2);
    expect(retry.pendingSync, isFalse);
    expect((await committedDay.get()).value, 2.75);
    expect((await missingDay.get()).value, 4.5);
  });

  testWidgets(
      'keeps OT restore independent of a pending whole-profile update',
      (tester) async {
    database.goOffline();
    await _waitUntil(
      () async => !DatabaseService.isOnline,
      'Realtime Database offline state before profile and OT queue test',
    );

    await DatabaseService.saveProfile(
      UserProfile(
        name: 'Queue Guard User',
        idNo: 'QUEUE-01',
        basic: 1000,
        allowance: 100,
        rate: 10,
        email: 'queue-guard@example.test',
      ),
    );
    expect(await DatabaseService.hasPendingChanges(), isTrue);

    final profileRestore = await DatabaseService.queueRestoreProfileField(
      'name',
      'Backup Name',
    );
    expect(profileRestore.skipped, isTrue);
    final localProfile =
        jsonDecode(preferences.getString('profile_$userId')!) as Map;
    expect(localProfile['name'], 'Queue Guard User');

    final outcome = await DatabaseService.queueRestoreMissingOTDay(
      2026,
      12,
      15,
      4.5,
    );
    expect(outcome.restored, isTrue);
    expect(outcome.queued, isTrue);
    expect(
      await DatabaseService.getMonthData(2026, 12),
      containsPair(15, 4.5),
    );

    database.goOnline();
    await _waitUntil(
      () async => DatabaseService.isOnline,
      'Realtime Database reconnection after profile and OT queue test',
    );
    final cloudProfileName = database.ref('users/$userId/profile/name');
    final cloudOtDay = database.ref('users/$userId/ot/2026_12/15');
    await _waitUntil(() async {
      final profile = await cloudProfileName.get();
      final ot = await cloudOtDay.get();
      return profile.value == 'Queue Guard User' &&
          ot.value == 4.5 &&
          !await DatabaseService.hasPendingChanges();
    }, 'whole-profile update and independent OT restore synchronization');

    expect((await cloudProfileName.get()).value, 'Queue Guard User');
    expect((await cloudOtDay.get()).value, 4.5);
  });

  testWidgets(
      'reconciles offline monthly target and holiday caches when cloud wins',
      (tester) async {
    final cloudTarget =
        database.ref('users/$userId/settings/monthlyTargets/2027_02');
    final cloudHoliday = database
        .ref('users/$userId/settings/holidays/2027_02/2027_02_05');
    await cloudTarget.set(150);
    await cloudHoliday.set(false);

    await preferences.setDouble('ot_target_${userId}_2027_02', 120);
    await preferences.setStringList('ot_holidays_$userId', []);

    database.goOffline();
    await _waitUntil(
      () async => !DatabaseService.isOnline,
      'Realtime Database offline state before settings restore',
    );

    final summary = await ExtraTools.restoreMissing({
      'format': 'ot-diary-backup-v1',
      'uid': userId,
      'complete': false,
      'status': 'PARTIAL',
      'profile': <String, dynamic>{},
      'ot': <String, dynamic>{},
      'targets': {'2027_02': 100},
      'holidays': ['2027_02_05'],
      'pendingOperations': <Map<String, dynamic>>[],
    });

    expect(summary.queuedForSync, 2);
    expect(summary.pendingSync, isTrue);
    expect(preferences.getDouble('ot_target_${userId}_2027_02'), 120);
    expect(
      preferences.getStringList('ot_holidays_$userId'),
      contains('2027_02_05'),
    );

    database.goOnline();
    await _waitUntil(
      () async => DatabaseService.isOnline,
      'Realtime Database reconnection after settings restore',
    );
    await _waitUntil(() async {
      final target = await cloudTarget.get();
      final holiday = await cloudHoliday.get();
      final localTarget =
          preferences.getDouble('ot_target_${userId}_2027_02');
      final localHolidays =
          preferences.getStringList('ot_holidays_$userId') ?? <String>[];
      return target.value == 150 &&
          holiday.value == false &&
          localTarget == 150 &&
          !localHolidays.contains('2027_02_05') &&
          !await DatabaseService.hasPendingChanges();
    }, 'cloud-wins target and holiday cache reconciliation');

    expect((await cloudTarget.get()).value, 150);
    expect((await cloudHoliday.get()).value, false);
    expect(preferences.getDouble('ot_target_${userId}_2027_02'), 150);
    expect(
      preferences.getStringList('ot_holidays_$userId'),
      isNot(contains('2027_02_05')),
    );
  });

  testWidgets('isolates offline OT queues when switching Firebase accounts',
      (tester) async {
    const password = 'TestPass123!';
    final suffix = DateTime.now().millisecondsSinceEpoch;
    final emailA = 'ot-diary-a-$suffix@example.test';
    final emailB = 'ot-diary-b-$suffix@example.test';

    final anonymousA = FirebaseAuth.instance.currentUser!;
    final linkedA = await anonymousA.linkWithCredential(
      EmailAuthProvider.credential(email: emailA, password: password),
    );
    final uidA = linkedA.user!.uid;
    expect(uidA, userId);

    database.goOffline();
    await _waitUntil(
      () async => !DatabaseService.isOnline,
      'Realtime Database offline state before account switch',
    );
    final restoreSummary = await ExtraTools.restoreMissing({
      'format': 'ot-diary-backup-v1',
      'uid': uidA,
      'complete': false,
      'status': 'PARTIAL',
      'profile': <String, dynamic>{},
      'ot': {
        '2026_12': {'8': 5.5},
      },
      'targets': {'2028_03': 135},
      'holidays': ['2028_03_05'],
      'pendingOperations': <Map<String, dynamic>>[],
    });
    expect(restoreSummary.queuedForSync, 3);
    expect(await DatabaseService.hasPendingChanges(), isTrue);

    await DatabaseService.onLogout();
    await FirebaseAuth.instance.signOut();
    final createdB = await FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: emailB,
      password: password,
    );
    final uidB = createdB.user!.uid;
    expect(uidB, isNot(uidA));
    expect(await DatabaseService.hasPendingChanges(), isFalse);
    expect(await DatabaseService.getMonthData(2026, 12), isEmpty);

    await DatabaseService.saveOTDay(2026, 12, 9, 6.5);
    expect(await DatabaseService.hasPendingChanges(), isTrue);

    database.goOnline();
    await _waitUntil(
      () async => DatabaseService.isOnline,
      'Realtime Database reconnection for second account',
    );
    final dayB = database.ref('users/$uidB/ot/2026_12/9');
    final dayA = database.ref('users/$uidA/ot/2026_12/8');
    final targetA =
        database.ref('users/$uidA/settings/monthlyTargets/2028_03');
    final holidayA =
        database.ref('users/$uidA/settings/holidays/2028_03/2028_03_05');
    await _waitUntil(() async {
      final cloudB = await dayB.get();
      final pendingB = await DatabaseService.hasPendingChanges();
      return cloudB.value == 6.5 && !pendingB;
    }, 'second account queue synchronization');
    expect((await dayB.get()).value, 6.5);
    // Do not read UID-A cloud paths while authenticated as UID-B: Firebase
    // correctly rejects cross-account reads. Verify UID-B's local cache and
    // queue isolation here, then inspect UID-A paths only after signing back in.
    expect(await DatabaseService.getMonthData(2026, 12), containsPair(9, 6.5));
    expect(await DatabaseService.hasPendingChanges(), isFalse);

    await DatabaseService.onLogout();
    await FirebaseAuth.instance.signOut();
    await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: emailA,
      password: password,
    );
    expect(FirebaseAuth.instance.currentUser!.uid, uidA);
    expect(await DatabaseService.hasPendingChanges(), isTrue);
    // UID-A is now the authenticated account, so these reads are authorized.
    // Its offline restore must still be queued and must not have leaked to
    // UID-B while the second account was active.
    expect((await dayA.get()).exists, isFalse);
    expect((await targetA.get()).exists, isFalse);
    expect((await holidayA.get()).exists, isFalse);

    await DatabaseService.syncPendingWrites();
    await _waitUntil(() async {
      final cloudA = await dayA.get();
      final target = await targetA.get();
      final holiday = await holidayA.get();
      final pendingA = await DatabaseService.hasPendingChanges();
      return cloudA.value == 5.5 &&
          target.value == 135 &&
          holiday.value == true &&
          !pendingA;
    }, 'first account restore queue synchronization after switching back');

    final monthA = await DatabaseService.getMonthData(2026, 12);
    expect(monthA, containsPair(8, 5.5));
    expect(monthA.containsKey(9), isFalse);
  });

  testWidgets(
      'stops an in-flight multi-record restore after the active account changes',
      (tester) async {
    const password = 'RestoreSwitch123!';
    final suffix = DateTime.now().millisecondsSinceEpoch;
    final emailA = 'restore-owner-a-$suffix@example.test';
    final emailB = 'restore-owner-b-$suffix@example.test';

    await DatabaseService.onLogout();
    await FirebaseAuth.instance.signOut();
    final createdA = await FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: emailA,
      password: password,
    );
    final uidA = createdA.user!.uid;

    final ot = <String, dynamic>{};
    // Keep this regression focused: enough records across multiple months
    // to exercise the account guard without hundreds of serial emulator writes.
    for (var month = 1; month <= 2; month++) {
      final monthKey = '2030_${month.toString().padLeft(2, '0')}';
      ot[monthKey] = <String, double>{
        for (var day = 1; day <= 4; day++) day.toString(): 2.5,
      };
    }
    final backup = <String, dynamic>{
      'format': 'ot-diary-backup-v1',
      'uid': uidA,
      'complete': false,
      'status': 'PARTIAL',
      'profile': <String, dynamic>{},
      'ot': ot,
      'targets': <String, dynamic>{},
      'holidays': <String>[],
      'pendingOperations': <Map<String, dynamic>>[],
    };

    // Start a deliberately multi-record restore, then change accounts while
    // its first cloud transaction is in flight. Later records must not leak
    // into the newly active account or continue under the previous session.
    final restore = ExtraTools.restoreMissing(
      backup,
      restoreTargets: false,
      restoreHolidays: false,
      restoreProfile: false,
    );
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await DatabaseService.onLogout();
    await FirebaseAuth.instance.signOut();
    final createdB = await FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: emailB,
      password: password,
    );
    final uidB = createdB.user!.uid;
    expect(uidB, isNot(uidA));

    await expectLater(restore, throwsA(anything));

    final markerB = await database.ref('users/$uidB/ot/2030_02/4').get();
    expect(markerB.exists, isFalse);

    await DatabaseService.onLogout();
    await FirebaseAuth.instance.signOut();
    await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: emailA,
      password: password,
    );
    expect(FirebaseAuth.instance.currentUser!.uid, uidA);
    final markerA = await database.ref('users/$uidA/ot/2030_02/4').get();
    expect(markerA.exists, isFalse);
  });

  testWidgets('recovers an unbound email draft after account creation crash',
      (tester) async {
    const password = 'RecoveryPass123!';
    final suffix = DateTime.now().millisecondsSinceEpoch;
    final email = 'ot-diary-recovery-$suffix@example.test';
    final profile = UserProfile(
      name: 'Recovery User',
      idNo: 'REC-$suffix',
      basic: 12000,
      allowance: 1000,
      rate: 60,
      email: email,
    );

    await DatabaseService.onLogout();
    await FirebaseAuth.instance.signOut();

    // Simulate a process death after saveDraft() but before bindDraftToUid().
    await RegistrationRecoveryService.saveDraft(email, profile);
    final created = await FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    final createdUid = created.user!.uid;
    await FirebaseAuth.instance.signOut();
    await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    expect(FirebaseAuth.instance.currentUser!.uid, createdUid);

    final recovered =
        await RegistrationRecoveryService.recoverForSignedInUser();
    expect(recovered?.name, 'Recovery User');
    expect(recovered?.email, email);

    final cloudProfile = database.ref('users/$createdUid/profile');
    await _waitUntil(
      () async => (await cloudProfile.child('name').get()).value == 'Recovery User',
      'recovered registration profile synchronization',
    );
    expect((await cloudProfile.child('email').get()).value, email);
  });

  testWidgets('does not claim a registration draft bound to another UID',
      (tester) async {
    const password = 'RecoveryPass123!';
    final suffix = DateTime.now().millisecondsSinceEpoch;
    final email = 'ot-diary-uid-guard-$suffix@example.test';
    final profile = UserProfile(
      name: 'Foreign Draft',
      idNo: 'UID-$suffix',
      basic: 9000,
      allowance: 500,
      rate: 45,
      email: email,
    );

    await DatabaseService.onLogout();
    await FirebaseAuth.instance.signOut();

    final emailKey = 'ot_registration_draft_email_${base64Url.encode(utf8.encode(email)).replaceAll('=', '')}';
    await preferences.setString(
      emailKey,
      jsonEncode(<String, dynamic>{
        'uid': userId,
        'profile': profile.toMap(),
      }),
    );

    final created = await FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    final currentUid = created.user!.uid;
    expect(currentUid, isNot(userId));

    final recovered =
        await RegistrationRecoveryService.recoverForSignedInUser();
    expect(recovered, isNull);
    expect(await database.ref('users/$currentUid/profile').get().then((s) => s.exists), isFalse);
  });

  testWidgets('does not overwrite an earlier unbound recovery draft',
      (tester) async {
    const password = 'RecoveryPass123!';
    final suffix = DateTime.now().millisecondsSinceEpoch;
    final email = 'ot-diary-preserve-draft-$suffix@example.test';
    final original = UserProfile(
      name: 'Original Draft',
      idNo: 'ORIG-$suffix',
      basic: 11000,
      allowance: 700,
      rate: 55,
      email: email,
    );
    final replacement = UserProfile(
      name: 'Replacement Draft',
      idNo: 'REPL-$suffix',
      basic: 15000,
      allowance: 900,
      rate: 75,
      email: email,
    );

    await DatabaseService.onLogout();
    await FirebaseAuth.instance.signOut();
    await RegistrationRecoveryService.saveDraft(email, original);
    await expectLater(
      RegistrationRecoveryService.saveDraft(email, replacement),
      throwsStateError,
    );

    await FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    await FirebaseAuth.instance.signOut();
    await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    final recovered =
        await RegistrationRecoveryService.recoverForSignedInUser();
    expect(recovered?.name, 'Original Draft');
    expect(recovered?.idNo, 'ORIG-$suffix');
  });

  testWidgets('recovers a missing pending profile photo after reselection',
      (tester) async {
    final currentUid = FirebaseAuth.instance.currentUser!.uid;
    final bytes = <int>[
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      0x00, 0x00, 0x00, 0x00,
    ];
    final firstSource = File(
      '${Directory.systemTemp.path}/ot-diary-photo-first-$currentUid.png',
    );
    final replacementSource = File(
      '${Directory.systemTemp.path}/ot-diary-photo-replacement-$currentUid.png',
    );
    await firstSource.writeAsBytes(bytes, flush: true);
    await replacementSource.writeAsBytes(bytes, flush: true);

    database.goOffline();
    await _waitUntil(
      () async => !DatabaseService.isOnline,
      'database offline state before queuing profile photo',
    );
    final missingPath = await DatabaseService.saveProfilePhoto(firstSource);
    expect(await File(missingPath).exists(), isTrue);
    await File(missingPath).delete();
    expect(await DatabaseService.hasPendingChanges(), isTrue);

    database.goOnline();
    await _waitUntil(
      () async => DatabaseService.isOnline,
      'database reconnection for missing photo recovery',
    );
    await _waitUntil(
      () async => DatabaseService.syncStatusLabel.startsWith('Recovery Required'),
      'missing profile photo recovery state',
    );
    expect(await DatabaseService.hasPendingChanges(), isTrue);

    await DatabaseService.saveProfilePhoto(replacementSource);
    final cloudPhotoUrl = database.ref('users/$currentUid/profile/photoUrl');
    await _waitUntil(() async {
      final url = await cloudPhotoUrl.get();
      return url.value is String &&
          (url.value as String).startsWith('http') &&
          !await DatabaseService.hasPendingChanges();
    }, 'replacement profile photo upload and metadata synchronization');

    expect(
      DatabaseService.syncStatusLabel.startsWith('Synced'),
      isTrue,
    );
    expect((await cloudPhotoUrl.get()).value, isA<String>());
    await firstSource.delete();
    await replacementSource.delete();
  });
}
