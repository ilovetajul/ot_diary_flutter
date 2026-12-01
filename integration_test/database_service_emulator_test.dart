import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ot_diary/firebase_options.dart';
import 'package:ot_diary/services/database_service.dart';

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
        storageBucket: configured.storageBucket,
      ),
    );

    await FirebaseAuth.instance.useAuthEmulator('10.0.2.2', 9099);
    database = FirebaseDatabase.instance;
    database.useDatabaseEmulator('10.0.2.2', 9000);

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
}
