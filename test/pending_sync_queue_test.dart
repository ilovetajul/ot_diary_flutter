import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ot_diary/utils/pending_sync_queue.dart';

void main() {
  group('PendingSyncQueue.decode', () {
    test('treats an absent queue as empty', () {
      expect(PendingSyncQueue.decode(null), isEmpty);
      expect(PendingSyncQueue.decode(''), isEmpty);
    });

    test('decodes a valid queue without changing its operations', () {
      final queue = {
        'users/u1/profile/rate': {'operation': 'setIfAbsent', 'value': 60},
      };
      expect(PendingSyncQueue.decode(jsonEncode(queue)), queue);
    });

    test('preserves malformed queue errors instead of silently clearing data', () {
      expect(
        () => PendingSyncQueue.decode('{bad json'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => PendingSyncQueue.decode(jsonEncode(['not', 'a', 'map'])),
        throwsA(isA<FormatException>()),
      );
    });
  });

  test('only accepts paths scoped to the exact signed-in UID', () {
    expect(PendingSyncQueue.isOwnedPath('users/user1/ot/2026_11/1', 'user1'), isTrue);
    expect(PendingSyncQueue.isOwnedPath('users/user10/ot/2026_11/1', 'user1'), isFalse);
    expect(PendingSyncQueue.isOwnedPath('users/user2/profile', 'user1'), isFalse);
  });

  test('compares queued operations before removing a completed snapshot', () {
    final sent = {'operation': 'set', 'value': 60};
    expect(PendingSyncQueue.sameOperation(sent, Map.of(sent)), isTrue);
    expect(
      PendingSyncQueue.sameOperation(sent, {'operation': 'set', 'value': 65}),
      isFalse,
    );
  });

  test('normalizes Firebase permission-denied error spellings', () {
    expect(PendingSyncQueue.isPermissionDenied('PERMISSION_DENIED'), isTrue);
    expect(PendingSyncQueue.isPermissionDenied('permission-denied'), isTrue);
    expect(PendingSyncQueue.isPermissionDenied('permission denied'), isTrue);
    expect(PendingSyncQueue.isPermissionDenied('network unavailable'), isFalse);
  });
}
