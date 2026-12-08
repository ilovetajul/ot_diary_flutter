import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ot_diary/utils/local_queue_transaction_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocalQueueTransactionStore', () {
    late LocalQueueTransactionStore store;
    late SharedPreferences preferences;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      preferences = await SharedPreferences.getInstance();
      store = LocalQueueTransactionStore();
    });

    test('commits a queue mutation and removes its journal', () async {
      final result = await store.withLock<int>(
        userId: 'user-a',
        action: (queue, prefs) async {
          queue['users/user-a/settings/monthlyTargets/2026_12'] = {
            'operation': 'set',
            'value': 160,
          };
          return 42;
        },
      );

      expect(result, 42);
      expect(
        jsonDecode(
          preferences.getString('ot_pending_sync_user-a')!,
        ),
        {
          'users/user-a/settings/monthlyTargets/2026_12': {
            'operation': 'set',
            'value': 160,
          },
        },
      );
      expect(
        preferences.getString('ot_transaction_journal_user-a'),
        isNull,
      );
    });

    test('preserves a malformed pending queue instead of clearing it',
        () async {
      const malformedQueue = '{not valid json';
      await preferences.setString(
        'ot_pending_sync_user-a',
        malformedQueue,
      );

      await expectLater(
        store.withLock<void>(
          userId: 'user-a',
          action: (queue, prefs) async {},
        ),
        throwsA(isA<FormatException>()),
      );

      expect(
        preferences.getString('ot_pending_sync_user-a'),
        malformedQueue,
      );
      expect(
        preferences.getString('ot_transaction_journal_user-a'),
        isNull,
      );
    });

    test('removes an empty pending queue after a successful transaction',
        () async {
      await preferences.setString(
        'ot_pending_sync_user-a',
        '{"users/user-a/settings/old":{"operation":"remove"}}',
      );

      await store.withLock<void>(
        userId: 'user-a',
        action: (queue, prefs) async {
          queue.clear();
        },
      );

      expect(
        preferences.getString('ot_pending_sync_user-a'),
        isNull,
      );
    });

    test('rolls back preference changes when the transaction callback fails',
        () async {
      const originalProfile = '{"name":"Before"}';
      const originalQueue =
          '{"users/user-a/settings/monthlyTargets/2026_11":{"operation":"set","value":120}}';
      await preferences.setString('profile_user-a', originalProfile);
      await preferences.setString('ot_pending_sync_user-a', originalQueue);

      await expectLater(
        store.withLock<void>(
          userId: 'user-a',
          action: (queue, prefs) async {
            await prefs.setString('profile_user-a', '{"name":"Changed"}');
            await prefs.setString('ot_user-a_2026_12', '{"1":4.0}');
            queue['users/user-a/settings/monthlyTargets/2026_12'] = {
              'operation': 'set',
              'value': 150,
            };
            throw StateError('simulated local write failure');
          },
        ),
        throwsA(isA<StateError>()),
      );

      expect(preferences.getString('profile_user-a'), originalProfile);
      expect(preferences.getString('ot_pending_sync_user-a'), originalQueue);
      expect(preferences.getString('ot_user-a_2026_12'), isNull);
      expect(
        preferences.getString('ot_transaction_journal_user-a'),
        isNull,
      );
    });

    test('recovers a pending journal and leaves another UID untouched',
        () async {
      const oldProfile = '{"name":"Original"}';
      const oldQueue =
          '{"users/user-a/ot/2026_11/1":{"operation":"set","value":3.5}}';
      final snapshot = {
        'profile_user-a': oldProfile,
        'ot_pending_sync_user-a': oldQueue,
        'ot_user-a_2026_11': '{"1":3.5}',
      };

      await preferences.setString('profile_user-a', '{"name":"Corrupt"}');
      await preferences.setString(
        'ot_pending_sync_user-a',
        '{"bad":"operation"}',
      );
      await preferences.setString('ot_user-a_2026_12', '{"2":4.0}');
      await preferences.setString('profile_user-b', '{"name":"Other user"}');
      await preferences.setString(
        'ot_transaction_journal_user-a',
        jsonEncode({'state': 'pending', 'snapshot': snapshot}),
      );

      // A fresh store instance models the next app process starting after
      // the previous process stopped with a durable pending journal.
      final restartedStore = LocalQueueTransactionStore();
      await restartedStore.recoverTransactionJournal(preferences, 'user-a');

      expect(preferences.getString('profile_user-a'), oldProfile);
      expect(preferences.getString('ot_pending_sync_user-a'), oldQueue);
      expect(preferences.getString('ot_user-a_2026_11'), '{"1":3.5}');
      expect(preferences.getString('ot_user-a_2026_12'), isNull);
      expect(
        preferences.getString('profile_user-b'),
        '{"name":"Other user"}',
      );
      expect(
        preferences.getString('ot_transaction_journal_user-a'),
        isNull,
      );
    });

    test('restores every supported SharedPreferences value type', () async {
      final snapshot = <String, dynamic>{
        'profile_user-a': '{"name":"Snapshot"}',
        'ot_user-a_2026_11': true,
        'ot_target_user-a_2026_11': 120,
        'ot_target_user-a_2026_12': 125.5,
        'ot_holidays_user-a': ['2026_11_30', '2026_12_01'],
        'ot_profile_photo_path_user-a': '/snapshot/avatar.jpg',
        'ot_pending_profile_photo_user-a': '/snapshot/pending.png',
      };

      await preferences.setString('profile_user-a', '{"name":"Changed"}');
      await preferences.setBool('ot_user-a_2026_11', false);
      await preferences.setInt('ot_target_user-a_2026_11', 1);
      await preferences.setDouble('ot_target_user-a_2026_12', 2.5);
      await preferences.setStringList('ot_holidays_user-a', ['2026_12_31']);
      await preferences.setString(
        'ot_profile_photo_path_user-a',
        '/changed/avatar.jpg',
      );
      await preferences.setString(
        'ot_pending_profile_photo_user-a',
        '/changed/pending.png',
      );
      await preferences.setString(
        'ot_transaction_journal_user-a',
        jsonEncode({'state': 'pending', 'snapshot': snapshot}),
      );

      await store.recoverTransactionJournal(preferences, 'user-a');

      expect(preferences.getString('profile_user-a'), snapshot['profile_user-a']);
      expect(preferences.getBool('ot_user-a_2026_11'), isTrue);
      expect(preferences.getInt('ot_target_user-a_2026_11'), 120);
      expect(preferences.getDouble('ot_target_user-a_2026_12'), 125.5);
      expect(
        preferences.getStringList('ot_holidays_user-a'),
        ['2026_11_30', '2026_12_01'],
      );
      expect(
        preferences.getString('ot_profile_photo_path_user-a'),
        '/snapshot/avatar.jpg',
      );
      expect(
        preferences.getString('ot_pending_profile_photo_user-a'),
        '/snapshot/pending.png',
      );
    });

    test('preserves a malformed or unknown-state journal for manual recovery',
        () async {
      await preferences.setString('profile_user-a', '{"name":"Keep"}');
      await preferences.setString(
        'ot_transaction_journal_user-a',
        '{invalid json',
      );

      await expectLater(
        store.recoverTransactionJournal(preferences, 'user-a'),
        throwsA(isA<FormatException>()),
      );
      expect(preferences.getString('profile_user-a'), '{"name":"Keep"}');
      expect(
        preferences.getString('ot_transaction_journal_user-a'),
        '{invalid json',
      );

      await preferences.setString(
        'ot_transaction_journal_user-a',
        jsonEncode({'state': 'unknown', 'snapshot': <String, dynamic>{}}),
      );
      await expectLater(
        store.recoverTransactionJournal(preferences, 'user-a'),
        throwsA(isA<FormatException>()),
      );
      expect(preferences.getString('profile_user-a'), '{"name":"Keep"}');
    });

    test('removes a committed journal without rolling back committed data',
        () async {
      await preferences.setString('profile_user-a', '{"name":"Committed"}');
      await preferences.setString(
        'ot_transaction_journal_user-a',
        jsonEncode({
          'state': 'committed',
          'snapshot': {'profile_user-a': '{"name":"Before"}'},
        }),
      );

      await store.recoverTransactionJournal(preferences, 'user-a');

      expect(
        preferences.getString('profile_user-a'),
        '{"name":"Committed"}',
      );
      expect(
        preferences.getString('ot_transaction_journal_user-a'),
        isNull,
      );
    });

    test('rejects a journal with an invalid state or snapshot shape',
        () async {
      await preferences.setString(
        'ot_transaction_journal_user-a',
        jsonEncode({'state': 123, 'snapshot': <String, dynamic>{}}),
      );

      await expectLater(
        store.recoverTransactionJournal(preferences, 'user-a'),
        throwsA(isA<FormatException>()),
      );
      expect(
        preferences.getString('ot_transaction_journal_user-a'),
        isNotNull,
      );
    });

    test('reports recovery-required when rollback journal is corrupted mid-write',
        () async {
      await preferences.setString('profile_user-a', '{"name":"Before"}');

      await expectLater(
        store.withLock<void>(
          userId: 'user-a',
          action: (queue, prefs) async {
            await prefs.setString('profile_user-a', '{"name":"Changed"}');
            await prefs.setString(
              'ot_transaction_journal_user-a',
              '{corrupted during write',
            );
            throw StateError('simulated transaction failure');
          },
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('recovery is required'),
          ),
        ),
      );

      expect(
        preferences.getString('profile_user-a'),
        '{"name":"Changed"}',
      );
      expect(
        preferences.getString('ot_transaction_journal_user-a'),
        '{corrupted during write',
      );
    });

    test('does not start a transaction when an earlier journal is malformed',
        () async {
      await preferences.setString(
        'ot_transaction_journal_user-a',
        '{broken before transaction',
      );

      await expectLater(
        store.withLock<void>(
          userId: 'user-a',
          action: (queue, prefs) async {
            fail('The action must not run while journal recovery is blocked');
          },
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        preferences.getString('ot_transaction_journal_user-a'),
        '{broken before transaction',
      );
    });

    test('preserves data when a journal contains a foreign UID key',
        () async {
      await preferences.setString('profile_user-a', '{"name":"Keep"}');
      await preferences.setString('profile_user-b', '{"name":"Do not touch"}');
      await preferences.setString(
        'ot_transaction_journal_user-a',
        jsonEncode({
          'state': 'pending',
          'snapshot': {'profile_user-b': '{"name":"Injected"}'},
        }),
      );

      await expectLater(
        store.recoverTransactionJournal(preferences, 'user-a'),
        throwsA(isA<FormatException>()),
      );

      expect(preferences.getString('profile_user-a'), '{"name":"Keep"}');
      expect(
        preferences.getString('profile_user-b'),
        '{"name":"Do not touch"}',
      );
      expect(
        preferences.getString('ot_transaction_journal_user-a'),
        isNotNull,
      );
    });

    test('validates all snapshot values before changing preferences',
        () async {
      await preferences.setString('profile_user-a', '{"name":"Keep"}');
      await preferences.setString(
        'ot_transaction_journal_user-a',
        jsonEncode({
          'state': 'pending',
          'snapshot': {'profile_user-a': {'not': 'a preference value'}},
        }),
      );

      await expectLater(
        store.recoverTransactionJournal(preferences, 'user-a'),
        throwsA(isA<FormatException>()),
      );

      expect(preferences.getString('profile_user-a'), '{"name":"Keep"}');
      expect(
        preferences.getString('ot_transaction_journal_user-a'),
        isNotNull,
      );
    });

    test('serializes concurrent mutations so neither queue write is lost',
        () async {
      final firstStarted = Completer<void>();
      final releaseFirst = Completer<void>();
      var secondStarted = false;

      final first = store.withLock<void>(
        userId: 'user-a',
        action: (queue, prefs) async {
          queue['users/user-a/settings/first'] = {
            'operation': 'set',
            'value': 1,
          };
          firstStarted.complete();
          await releaseFirst.future;
        },
      );

      await firstStarted.future;

      final second = store.withLock<void>(
        userId: 'user-a',
        action: (queue, prefs) async {
          secondStarted = true;
          queue['users/user-a/settings/second'] = {
            'operation': 'set',
            'value': 2,
          };
        },
      );

      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(secondStarted, isFalse);

      releaseFirst.complete();
      await Future.wait([first, second]);

      final queue = jsonDecode(
        preferences.getString('ot_pending_sync_user-a')!,
      ) as Map;
      expect(queue.keys, containsAll([
        'users/user-a/settings/first',
        'users/user-a/settings/second',
      ]));
    });

    test('recognizes only preference keys owned by the requested UID', () {
      expect(
        LocalQueueTransactionStore.isUserDataKey('ot_user-a_2026_11', 'user-a'),
        isTrue,
      );
      expect(
        LocalQueueTransactionStore.isUserDataKey(
          'ot_target_user-a_2026_11',
          'user-a',
        ),
        isTrue,
      );
      expect(
        LocalQueueTransactionStore.isUserDataKey('ot_holidays_user-a', 'user-a'),
        isTrue,
      );
      expect(
        LocalQueueTransactionStore.isUserDataKey('profile_user-a', 'user-a'),
        isTrue,
      );
      expect(
        LocalQueueTransactionStore.isUserDataKey('profile_user-b', 'user-a'),
        isFalse,
      );
      expect(
        LocalQueueTransactionStore.isUserDataKey('unrelated_preference', 'user-a'),
        isFalse,
      );
    });
  });
}
