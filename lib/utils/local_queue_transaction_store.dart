import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'pending_sync_queue.dart';

typedef QueueTransactionAction<T> = Future<T> Function(
  Map<String, dynamic> queue,
  SharedPreferences preferences,
);

/// Serializes local queue mutations and protects their preference changes with
/// a recoverable snapshot journal. DatabaseService delegates its local queue
/// transactions here so the persistence boundary can be tested independently.
class LocalQueueTransactionStore {
  Future<void> _lock = Future<void>.value();

  static String journalKey(String userId) =>
      'ot_transaction_journal_$userId';

  static String pendingKey(String userId) => 'ot_pending_sync_$userId';

  static String profileKey(String userId) => 'profile_$userId';

  static String photoPathKey(String userId) =>
      'ot_profile_photo_path_$userId';

  static String pendingPhotoKey(String userId) =>
      'ot_pending_profile_photo_$userId';

  static bool isUserDataKey(String key, String userId) {
    return key.startsWith('ot_${userId}_') ||
        key.startsWith('ot_target_${userId}_') ||
        key == 'ot_holidays_$userId' ||
        key == profileKey(userId) ||
        key == pendingKey(userId) ||
        key == photoPathKey(userId) ||
        key == pendingPhotoKey(userId);
  }

  static bool _isSupportedPreferenceValue(Object? value) {
    if (value is String || value is bool || value is int || value is double) {
      return true;
    }
    return value is List && value.every((item) => item is String);
  }

  Future<T> withLock<T>({
    required String userId,
    required QueueTransactionAction<T> action,
  }) {
    final completer = Completer<T>();
    _lock = _lock.then((_) async {
      try {
        final preferences = await SharedPreferences.getInstance();
        await recoverTransactionJournal(preferences, userId);
        await _beginTransactionJournal(preferences, userId);

        try {
          final queue = PendingSyncQueue.decode(
            preferences.getString(pendingKey(userId)),
          );
          final result = await action(queue, preferences);
          await _writeQueue(preferences, queue, userId);

          final key = journalKey(userId);
          final rawJournal = preferences.getString(key);
          if (rawJournal == null) {
            throw StateError('Transaction recovery journal disappeared');
          }
          final journal = jsonDecode(rawJournal) as Map;
          journal['state'] = 'committed';
          final committed = await preferences.setString(
            key,
            jsonEncode(journal),
          );
          if (!committed) {
            throw StateError('Could not mark local transaction committed');
          }
          // A leftover committed journal is safe: recovery only removes it.
          await preferences.remove(key);
          completer.complete(result);
        } catch (error, stackTrace) {
          try {
            await recoverTransactionJournal(preferences, userId);
          } catch (recoveryError) {
            completer.completeError(
              StateError(
                'Local transaction failed and recovery is required: $recoveryError',
              ),
              stackTrace,
            );
            return;
          }
          completer.completeError(error, stackTrace);
        }
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<void> recoverTransactionJournal(
    SharedPreferences preferences,
    String userId,
  ) async {
    final key = journalKey(userId);
    final raw = preferences.getString(key);
    if (raw == null) return;

    final decoded = jsonDecode(raw);
    if (decoded is! Map ||
        decoded['state'] is! String ||
        decoded['snapshot'] is! Map) {
      throw FormatException(
        'Transaction journal is malformed; original data retained',
      );
    }

    if (decoded['state'] == 'committed') {
      await preferences.remove(key);
      return;
    }
    if (decoded['state'] != 'pending') {
      throw FormatException(
        'Transaction journal state is unknown; original data retained',
      );
    }

    final snapshot = Map<String, dynamic>.from(decoded['snapshot'] as Map);
    // Validate the complete snapshot before mutating any preference. A corrupt
    // or cross-account journal must never partially restore or delete data.
    for (final entry in snapshot.entries) {
      if (!isUserDataKey(entry.key, userId)) {
        throw FormatException(
          'Transaction journal contains a foreign preference key',
        );
      }
      if (!_isSupportedPreferenceValue(entry.value)) {
        throw FormatException(
          'Transaction journal contains an unsupported preference value',
        );
      }
    }

    final currentKeys = preferences
        .getKeys()
        .where((candidate) => isUserDataKey(candidate, userId))
        .toList();
    for (final candidate in currentKeys) {
      if (!snapshot.containsKey(candidate)) {
        await preferences.remove(candidate);
      }
    }
    for (final entry in snapshot.entries) {
      await _restorePreferenceValue(
        preferences,
        entry.key,
        entry.value,
      );
    }
    await preferences.remove(key);
  }

  Future<void> _beginTransactionJournal(
    SharedPreferences preferences,
    String userId,
  ) async {
    final snapshot = <String, dynamic>{};
    for (final key in preferences
        .getKeys()
        .where((candidate) => isUserDataKey(candidate, userId))) {
      snapshot[key] = preferences.get(key);
    }
    final saved = await preferences.setString(
      journalKey(userId),
      jsonEncode(<String, dynamic>{
        'state': 'pending',
        'snapshot': snapshot,
      }),
    );
    if (!saved) {
      throw StateError('Could not persist transaction recovery journal');
    }
  }

  Future<void> _writeQueue(
    SharedPreferences preferences,
    Map<String, dynamic> queue,
    String userId,
  ) async {
    if (queue.isEmpty) {
      final removed = await preferences.remove(pendingKey(userId));
      if (!removed) {
        throw StateError('Could not persist empty pending sync queue');
      }
    } else {
      final saved = await preferences.setString(
        pendingKey(userId),
        jsonEncode(queue),
      );
      if (!saved) {
        throw StateError('Could not persist pending sync operations');
      }
    }
  }

  Future<void> _restorePreferenceValue(
    SharedPreferences preferences,
    String key,
    Object? value,
  ) async {
    bool saved;
    if (value is String) {
      saved = await preferences.setString(key, value);
    } else if (value is bool) {
      saved = await preferences.setBool(key, value);
    } else if (value is int) {
      saved = await preferences.setInt(key, value);
    } else if (value is double) {
      saved = await preferences.setDouble(key, value);
    } else if (value is List && value.every((item) => item is String)) {
      saved = await preferences.setStringList(
        key,
        List<String>.from(value),
      );
    } else {
      throw StateError(
        'Unsupported preference type during transaction recovery: $key',
      );
    }
    if (!saved) {
      throw StateError('Could not restore preference: $key');
    }
  }
}
