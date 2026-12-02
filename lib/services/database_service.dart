import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user_profile.dart';
import '../utils/ot_entry_validator.dart';
import '../utils/profile_photo_validator.dart';
import '../utils/profile_restore_reconciler.dart';
import '../utils/profile_input_validator.dart';
import '../utils/settings_restore_reconciler.dart';
import '../utils/ot_cache_codec.dart';
import '../utils/pending_sync_queue.dart';
import '../utils/restore_item_result.dart';
import '../utils/local_queue_transaction_store.dart';
import '../utils/ot_restore_reconciler.dart';
import '../utils/ot_backup_merger.dart';

class CloudSettingReadResult {
  const CloudSettingReadResult({
    required this.readable,
    required this.exists,
    this.value,
  });

  const CloudSettingReadResult.unavailable()
      : readable = false,
        exists = false,
        value = null;

  final bool readable;
  final bool exists;
  final Object? value;
}

/// Local-first data access.
///
/// Existing cloud paths are intentionally preserved:
/// users/{uid}/profile
/// users/{uid}/ot/{yyyy_MM}/{day}
///
/// New profile photo metadata is an additive `photoUrl` field only.
class DatabaseService {
  static final FirebaseAuth _auth = FirebaseAuth.instance;
  static final FirebaseDatabase _db = FirebaseDatabase.instance;

  static bool _initialized = false;
  static bool _connected = false;
  static bool _syncing = false;
  static int _queueRevision = 0;
  static Timer? _syncRetryTimer;
  static String? _syncRetryUid;
  static int _syncRetryAttempt = 0;
  static String? _syncBlockedUid;
  static String? _syncRecoveryUid;
  static String _syncStatus = 'saved_on_device';
  static String _syncError = '';

  static String get syncStatusLabel {
    switch (_syncStatus) {
      case 'syncing': return 'Syncing — ক্লাউডে পাঠানো হচ্ছে';
      case 'synced': return 'Synced — ক্লাউডে সেভ হয়েছে';
      case 'permission_denied': return 'Permission Denied — Firebase Rules/Access পরীক্ষা করুন';
      case 'sync_failed': return 'Sync Failed — ডেটা ডিভাইসে আছে, পুনরায় চেষ্টা হবে';
      case 'waiting_to_sync': return 'Waiting to Sync — ইন্টারনেট/Retry অপেক্ষায়';
      case 'recovery_required': return 'Recovery Required — Profile Photo ফাইল পুনরায় নির্বাচন করুন';
      default: return 'Saved on Device — লোকাল ডেটা সংরক্ষিত';
    }
  }
  static String get syncError => _syncError;

  static String get uid => _auth.currentUser!.uid;
  static bool get isLoggedIn => _auth.currentUser != null;
  static bool get isOnline => _connected;

  static String _monthKey(int year, int month) =>
      '${year}_${month.toString().padLeft(2, '0')}';

  static String _cacheKey(String key, [String? userId]) => 'ot_${userId ?? uid}_$key';
  static Object? _validatedCloudProfileField(String field, Object? raw) {
    if (['name', 'idNo', 'email'].contains(field)) {
      if (raw is! String) return null;
      final value = raw.trim();
      if (field == 'name' && !ProfileInputValidator.isValidName(value)) {
        return null;
      }
      if (field == 'idNo' && !ProfileInputValidator.isValidId(value)) {
        return null;
      }
      if (field == 'email' && !ProfileInputValidator.isValidEmail(value)) {
        return null;
      }
      return value;
    }

    final max = field == 'rate'
        ? ProfileInputValidator.maxOtRate
        : field == 'basic'
            ? ProfileInputValidator.maxBasicSalary
            : field == 'allowance'
                ? ProfileInputValidator.maxAllowance
                : -1.0;
    if (max < 0) return null;
    return ProfileInputValidator.parseNonNegativeFinite(
      raw?.toString() ?? '',
      max: max,
    );
  }

  static String _profileKey([String? userId]) => 'profile_${userId ?? uid}';
  static String _photoPathKey([String? userId]) => 'ot_profile_photo_path_${userId ?? uid}';
  static String _pendingPhotoKey([String? userId]) => 'ot_pending_profile_photo_${userId ?? uid}';
  static Future<void> initialize() async {
    if (_initialized) return;

    // Realtime Database disk persistence also retains queued writes.
    // This must be enabled before creating user data references.
    try {
      _db.setPersistenceEnabled(true);
    } catch (_) {
      // If the SDK has already initialized persistence, keep going.
    }

    _db.ref('.info/connected').onValue.listen((event) {
      _connected = event.snapshot.value == true;
      if (_connected) {
        unawaited(syncPendingWrites());
      }
    });

    _initialized = true;
  }

  static final LocalQueueTransactionStore _queueStore =
      LocalQueueTransactionStore();

  static Future<T> _withQueueLock<T>(
    Future<T> Function(
      Map<String, dynamic> queue,
      SharedPreferences prefs,
    ) action, {
    String? userId,
  }) {
    final operationUid = userId ?? _auth.currentUser?.uid;
    if (operationUid == null) {
      return Future<T>.error(StateError('No authenticated account'));
    }
    return _queueStore.withLock<T>(
      userId: operationUid,
      action: action,
    );
  }

  static Future<bool> _hasPendingPrefix(
    String prefix, {
    String? userId,
  }) {
    return _withQueueLock<bool>((queue, prefs) async {
      return queue.keys.any(
        (path) => path == prefix || path.startsWith('$prefix/'),
      );
    }, userId: userId);
  }

  /// Returns a validated, UID-scoped queue snapshot under the same lock
  /// used by queue mutations. Malformed queues are preserved and rejected.
  static Future<Map<String, dynamic>> pendingQueueSnapshot({
    String? userId,
  }) async {
    final operationUid = userId ?? _auth.currentUser?.uid;
    if (operationUid == null) return <String, dynamic>{};
    if (_auth.currentUser?.uid != operationUid) {
      throw StateError('Account changed');
    }
    return _withQueueLock<Map<String, dynamic>>((queue, prefs) async {
      if (_auth.currentUser?.uid != operationUid) {
        throw StateError('Account changed');
      }
      return Map<String, dynamic>.from(queue);
    }, userId: operationUid);
  }

  static Future<void> syncPendingWrites({bool force = false}) async {
    final syncUid = _auth.currentUser?.uid;
    if (syncUid == null) {
      _syncStatus = 'saved_on_device';
      return;
    }
    if (force) {
      if (_syncBlockedUid == syncUid) _syncBlockedUid = null;
      if (_syncRecoveryUid == syncUid) _syncRecoveryUid = null;
      _syncRetryAttempt = 0;
      _syncRetryTimer?.cancel();
      _syncRetryTimer = null;
      _syncRetryUid = syncUid;
    }
    if (_syncRecoveryUid == syncUid) {
      _syncStatus = 'recovery_required';
      return;
    }
    if (!_connected) {
      _syncStatus = 'waiting_to_sync';
      return;
    }
    if (_syncBlockedUid == syncUid) {
      _syncStatus = 'permission_denied';
      return;
    }
    if (_syncing) return;

    _syncing = true;
    _syncStatus = 'syncing';
    _syncError = '';
    final startingRevision = _queueRevision;
    var failed = false;
    var permissionDenied = false;
    try {
      final queueSnapshot = await _withQueueLock<Map<String, dynamic>>(
        (queue, prefs) async => Map<String, dynamic>.from(queue),
        userId: syncUid,
      );
      for (final path in queueSnapshot.keys) {
        if (_auth.currentUser?.uid != syncUid) {
          failed = true;
          _syncError = 'Account changed during sync';
          break;
        }
        if (!PendingSyncQueue.isOwnedPath(path, syncUid)) {
          failed = true;
          _syncError = 'Queued path is outside the signed-in UID';
          break;
        }
        final rawItem = queueSnapshot[path];
        if (rawItem is! Map) {
          failed = true;
          _syncError = 'Pending queue operation is malformed';
          break;
        }
        final item = Map<String, dynamic>.from(rawItem);
        try {
          final reference = _db.ref(path);
          // Do not wrap a Firebase write in Future.timeout: timeout does not
          // cancel the underlying server write. A late completion could then
          // overwrite a newer value for the same path. Keep each path's writes
          // ordered until Firebase acknowledges or returns an actual error;
          // Firebase's persistent offline queue handles disconnect/reconnect.
          if (item['operation'] == 'remove') {
            await reference.remove();
          } else if (item['operation'] == 'update') {
            final values = Map<String, Object?>.from(item['value'] as Map);
            await reference.update(values);
          } else if (item['operation'] == 'set') {
            await reference.set(item['value']);
          } else if (item['operation'] == 'setIfAbsent') {
            final result = await reference.runTransaction((currentData) {
              if (currentData != null) return Transaction.abort();
              return Transaction.success(item['value']);
            }, applyLocally: false);
            await _reconcileRestoredProfileCache(
              syncUid,
              path,
              item['value'],
              result.snapshot.value,
            );
            await _reconcileRestoredOTCache(
              syncUid,
              path,
              item['value'],
              result.snapshot.value,
            );
            await _reconcileRestoredSettingsCache(
              syncUid,
              path,
              item['value'],
              result.snapshot.value,
            );
          } else {
            throw StateError('Unknown pending operation');
          }
          await _withQueueLock<void>((latestQueue, prefs) async {
            if (PendingSyncQueue.sameOperation(latestQueue[path], item)) {
              latestQueue.remove(path);
            }
          }, userId: syncUid);
        } catch (error) {
          failed = true;
          _syncError = error.toString();
          final normalized = error.toString().toLowerCase();
          permissionDenied = normalized.contains('permission_denied') ||
              normalized.contains('permission-denied') ||
              normalized.contains('permission denied');
          if (permissionDenied) _syncBlockedUid = syncUid;
          break;
        }
      }
      if (_auth.currentUser?.uid == syncUid && !failed) {
        final prefs = await SharedPreferences.getInstance();
        final photoSynced = await _syncPendingProfilePhoto(prefs, syncUid);
        if (!photoSynced) {
          failed = true;
          final normalized = _syncError.toLowerCase();
          permissionDenied = normalized.contains('permission_denied') ||
              normalized.contains('permission-denied') ||
              normalized.contains('permission denied');
          if (permissionDenied) _syncBlockedUid = syncUid;
        }
      }
    } catch (error) {
      failed = true;
      _syncError = error.toString();
      final normalized = error.toString().toLowerCase();
      permissionDenied = normalized.contains('permission_denied') ||
          normalized.contains('permission-denied') ||
          normalized.contains('permission denied');
      if (permissionDenied) _syncBlockedUid = syncUid;
    } finally {
      _syncing = false;
      if (_auth.currentUser?.uid != syncUid) {
        if (_auth.currentUser?.uid != null && _connected) {
          unawaited(syncPendingWrites());
        }
        return;
      }
      if (failed) {
        _syncStatus = _syncRecoveryUid == syncUid
            ? 'recovery_required'
            : (permissionDenied ? 'permission_denied' : 'sync_failed');
        if (!permissionDenied && _syncRecoveryUid != syncUid) {
          _scheduleSyncRetry(syncUid);
        }
      } else {
        _syncRetryAttempt = 0;
        _syncRetryTimer?.cancel();
        _syncRetryTimer = null;
        _syncRetryUid = syncUid;
        var pending = true;
        try {
          pending = await hasPendingChanges();
        } catch (error) {
          _syncError = error.toString();
        }
        _syncStatus = pending ? 'waiting_to_sync' : 'synced';
        if (pending) _scheduleSyncRetry(syncUid);
        if (!pending &&
            _connected &&
            _queueRevision > startingRevision) {
          unawaited(syncPendingWrites());
        }
      }
    }
  }

  static void _scheduleSyncRetry(String userId) {
    // A timer belonging to a previous account must not suppress this UID's
    // retry. Keep only one active worker/timer, but transfer timer ownership
    // safely when the signed-in account changes.
    if (_syncRetryUid != userId) {
      _syncRetryTimer?.cancel();
      _syncRetryTimer = null;
      _syncRetryAttempt = 0;
      _syncRetryUid = userId;
    } else if (_syncRetryTimer?.isActive ?? false) {
      return;
    }

    _syncRetryAttempt++;
    final exponent = (_syncRetryAttempt - 1).clamp(0, 6);
    final delaySeconds = 1 << exponent;
    _syncRetryTimer = Timer(Duration(seconds: delaySeconds), () {
      if (_syncRetryUid != userId) return;
      _syncRetryTimer = null;
      if (_auth.currentUser?.uid == userId &&
          _connected &&
          _syncBlockedUid != userId) {
        unawaited(syncPendingWrites());
      }
    });
  }

  static Future<bool> _syncPendingProfilePhoto(
    SharedPreferences prefs,
    String userId,
  ) async {
    final localPath = prefs.getString(_pendingPhotoKey(userId));
    if (localPath == null || localPath.isEmpty) return true;

    try {
      if (_auth.currentUser?.uid != userId) return false;
      final file = File(localPath);
      if (!await file.exists()) {
        _syncRecoveryUid = userId;
        _syncError = 'Pending profile photo file is missing: select the photo again';
        return false;
      }

      final extension = localPath.split('.').last.toLowerCase();
      final safeExtension = ['png', 'webp'].contains(extension)
          ? extension
          : 'jpg';
      final contentType = safeExtension == 'png'
          ? 'image/png'
          : safeExtension == 'webp'
              ? 'image/webp'
              : 'image/jpeg';

      final storageRef = FirebaseStorage.instance
          .ref()
          .child('users/$userId/profile/avatar.$safeExtension');

      if (_auth.currentUser?.uid != userId) return false;
      // Upload is a mutation: Future.timeout would leave the upload running
      // after reporting failure. Await its actual completion so the pending
      // photo record remains authoritative until success or a real error.
      final uploaded = await storageRef.putFile(
        file,
        SettableMetadata(contentType: contentType),
      );

      final downloadUrl = await uploaded.ref
          .getDownloadURL()
          .timeout(const Duration(seconds: 15));

      if (_auth.currentUser?.uid != userId) return false;
      // Do not let a slower old upload replace a newer photo selection.
      if (prefs.getString(_pendingPhotoKey(userId)) != localPath) return true;

      // The URL write must finish before clearing the pending photo marker.
      await _db.ref('users/$userId/profile/photoUrl').set(downloadUrl);

      final cachedProfile = prefs.getString(_profileKey(userId));
      if (cachedProfile != null) {
        try {
          final map = Map<String, dynamic>.from(
            jsonDecode(cachedProfile) as Map,
          );
          map['photoUrl'] = downloadUrl;
          final saved = await prefs.setString(_profileKey(userId), jsonEncode(map));
          if (!saved) throw StateError('Could not update local profile photo URL');
        } catch (_) {
          // Cloud update succeeded; local profile cache can be rebuilt later.
        }
      }

      if (prefs.getString(_pendingPhotoKey(userId)) == localPath) {
        await prefs.remove(_pendingPhotoKey(userId));
      }
      return true;
    } catch (error) {
      _syncError = error.toString();
      return false;
    }
  }

  /// Queue a UID-scoped settings write using the same durable offline queue.
  static Future<bool> queueUserSetting(
    String path, {
    Object? value,
    bool remove = false,
    bool onlyIfAbsent = false,
  }) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null || !path.startsWith('users/$userId/settings/')) {
      throw StateError('Settings path is not scoped to the signed-in UID');
    }
    var queued = false;
    await _withQueueLock<void>((queue, prefs) async {
      if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
      if (!onlyIfAbsent || !queue.containsKey(path)) {
        queue[path] = <String, dynamic>{
          'operation': onlyIfAbsent ? 'setIfAbsent' : (remove ? 'remove' : 'set'),
          'value': remove ? null : value,
        };
        _queueRevision++;
        queued = true;
      }
    }, userId: userId);
    if (_connected && _auth.currentUser?.uid == userId) {
      unawaited(syncPendingWrites());
    } else {
      _syncStatus = 'waiting_to_sync';
    }
    return queued;
  }

  /// Distinguishes a successful cloud read of a missing value from an
  /// unavailable read. Callers must not treat a network failure as absence.
  static Future<CloudSettingReadResult> readCloudSettingResult(String path) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null || !_connected ||
        !path.startsWith('users/$userId/settings/')) {
      return const CloudSettingReadResult.unavailable();
    }
    if (await _hasPendingPrefix(path, userId: userId)) {
      return const CloudSettingReadResult.unavailable();
    }
    try {
      final snapshot = await _db.ref(path).get().timeout(const Duration(seconds: 8));
      if (_auth.currentUser?.uid != userId) {
        return const CloudSettingReadResult.unavailable();
      }
      return CloudSettingReadResult(
        readable: true,
        exists: snapshot.exists,
        value: snapshot.value,
      );
    } catch (_) {
      return const CloudSettingReadResult.unavailable();
    }
  }

  /// Backward-compatible nullable wrapper for existing callers.
  static Future<Object?> readCloudSetting(String path) async {
    final result = await readCloudSettingResult(path);
    return result.readable && result.exists ? result.value : null;
  }

  static Future<bool> hasPendingChanges() async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return false;
    return _withQueueLock<bool>((queue, prefs) async {
      return queue.isNotEmpty ||
          (prefs.getString(_pendingPhotoKey(userId))?.isNotEmpty ?? false);
    }, userId: userId);
  }

  static Future<void> saveProfile(UserProfile profile) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return;
    await _withQueueLock<void>((queue, prefs) async {
      if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
      final cloudProfileMap = profile.toMap()..remove('photoUrl');
      String? cachedPhotoUrl;
      final cached = prefs.getString(_profileKey(userId));
      if (cached != null) {
        try {
          final cachedMap = Map<String, dynamic>.from(jsonDecode(cached) as Map);
          cachedPhotoUrl = cachedMap['photoUrl']?.toString();
        } catch (_) {}
      }
      final localProfileMap = <String, dynamic>{
        ...cloudProfileMap,
        if (cachedPhotoUrl != null && cachedPhotoUrl.isNotEmpty)
          'photoUrl': cachedPhotoUrl
        else if (profile.photoUrl != null)
          'photoUrl': profile.photoUrl,
      };
      final cachedSaved = await prefs.setString(
        _profileKey(userId),
        jsonEncode(localProfileMap),
      );
      if (!cachedSaved) throw StateError('Could not save profile cache');
      queue['users/$userId/profile'] = <String, dynamic>{
        'operation': 'update',
        'value': cloudProfileMap,
      };
      _queueRevision++;
      if (!_connected) _syncStatus = 'waiting_to_sync';
    }, userId: userId);
    if (_connected && _auth.currentUser?.uid == userId) {
      unawaited(syncPendingWrites());
    }
  }

  static Future<UserProfile?> getProfile() async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return null;
    if (_connected) unawaited(syncPendingWrites());
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_profileKey(userId));
    final profileHasPendingWrite =
        await _hasPendingPrefix('users/$userId/profile', userId: userId);
    if (_connected && !profileHasPendingWrite) {
      try {
        final snapshot = await _db
            .ref('users/$userId/profile')
            .get()
            .timeout(const Duration(seconds: 6));
        if (_auth.currentUser?.uid != userId) return null;
        if (snapshot.exists && snapshot.value is Map) {
          final profile = UserProfile.fromMap(snapshot.value as Map);
          await prefs.setString(_profileKey(userId), jsonEncode(profile.toMap()));
          return profile;
        }
      } catch (_) {}
    }
    if (_auth.currentUser?.uid != userId) return null;
    if (cached != null) {
      try {
        return UserProfile.fromMap(jsonDecode(cached) as Map);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  static Future<Map<int, double>> getMonthData(
    int year,
    int month,
  ) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return <int, double>{};
    if (year < 1900 || year > 2100 || month < 1 || month > 12) {
      throw ArgumentError('Invalid OT month');
    }
    final key = _monthKey(year, month);
    final prefs = await SharedPreferences.getInstance();
    final cachedRaw = prefs.getString(_cacheKey(key, userId));
    var local = <int, double>{};
    if (cachedRaw != null) {
      try {
        local = OtCacheCodec.decodeHours(jsonDecode(cachedRaw), year: year, month: month);
      } catch (_) {}
    }
    final path = 'users/$userId/ot/$key';
    final hasPending = await _hasPendingPrefix(path, userId: userId);
    if (_connected && !hasPending) {
      try {
        final snapshot = await _db.ref(path).get().timeout(const Duration(seconds: 6));
        if (_auth.currentUser?.uid != userId) return <int, double>{};
        final cloud = OtCacheCodec.decodeHours(snapshot.value, year: year, month: month);
        return await _withQueueLock<Map<int, double>>((queue, preferences) async {
          if (queue.keys.any((p) => p == path || p.startsWith('$path/'))) {
            final latest = preferences.getString(_cacheKey(key, userId));
            return latest == null
                ? <int, double>{}
                : OtCacheCodec.decodeHours(jsonDecode(latest), year: year, month: month);
          }
          final saved = await preferences.setString(
            _cacheKey(key, userId),
            jsonEncode(OtCacheCodec.encodeHours(cloud)),
          );
          if (!saved) throw StateError('Could not save month cache');
          return cloud;
        }, userId: userId);
      } catch (_) {}
    }
    return _auth.currentUser?.uid == userId ? local : <int, double>{};
  }

  static Future<void> saveOTDay(
    int year,
    int month,
    int day,
    double hours, {
    String? userId,
  }) async {
    final operationUid = userId ?? _auth.currentUser?.uid;
    if (operationUid == null) return;
    if (_auth.currentUser?.uid != operationUid) throw StateError('Account changed');
    OtEntryValidator.validate(year, month, day, hours);
    final key = _monthKey(year, month);
    final cacheKey = _cacheKey(key, operationUid);
    final path = 'users/$operationUid/ot/$key/$day';
    await _withQueueLock<void>((queue, prefs) async {
      if (_auth.currentUser?.uid != operationUid) throw StateError('Account changed');
      final raw = prefs.getString(cacheKey);
      Map<String, dynamic> local = <String, dynamic>{};
      if (raw != null) {
        try {
          local = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        } catch (_) {}
      }
      if (hours == 0) {
        local.remove(day.toString());
      } else {
        local[day.toString()] = hours;
      }
      final cacheSaved = await prefs.setString(cacheKey, jsonEncode(local));
      if (!cacheSaved) throw StateError('Could not save OT cache');
      queue[path] = <String, dynamic>{
        'operation': hours == 0 ? 'remove' : 'set',
        'value': hours > 0 ? hours : null,
      };
      _queueRevision++;
      if (!_connected) _syncStatus = 'waiting_to_sync';
    }, userId: operationUid);
    if (_connected && _auth.currentUser?.uid == operationUid) {
      unawaited(syncPendingWrites());
    }
  }

  /// Restore one OT day without replacing a queued user edit or deletion.
  /// Offline restore is durable and reconciled when the account reconnects.
  static Future<RestoreItemResult> queueRestoreMissingOTDay(
    int year,
    int month,
    int day,
    double backupHours,
  ) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) throw StateError('No authenticated account');
    OtEntryValidator.validate(year, month, day, backupHours);
    if (backupHours <= 0) throw ArgumentError('Restore OT must be greater than zero');

    final key = _monthKey(year, month);
    final cacheKey = _cacheKey(key, userId);
    final path = 'users/$userId/ot/$key/$day';
    var outcome = const RestoreItemResult();
    await _withQueueLock<void>((queue, prefs) async {
      if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
      final raw = prefs.getString(cacheKey);
      Map<int, double> local = <int, double>{};
      if (raw != null) {
        try {
          local = OtCacheCodec.decodeHours(jsonDecode(raw), year: year, month: month);
        } catch (_) {
          throw StateError('Local OT cache is malformed; preserve it and recover before restore');
        }
      }

      final localValue = local[day];
      if (queue.containsKey(path)) {
        final pending = queue[path];
        if (pending is! Map || pending['operation'] != 'setIfAbsent') {
          outcome = const RestoreItemResult(skipped: true);
          return;
        }
        final pendingHours = double.tryParse(pending['value'].toString());
        if (pendingHours == null || !pendingHours.isFinite || pendingHours <= 0 || pendingHours > 24) {
          throw StateError('Pending OT restore value is invalid; preserve the queue and recover before restore');
        }
        var cached = false;
        if (localValue == null) {
          local[day] = pendingHours;
          final saved = await prefs.setString(cacheKey, jsonEncode(OtCacheCodec.encodeHours(local)));
          if (!saved) throw StateError('Could not recover pending restored OT cache');
          cached = true;
        }
        outcome = RestoreItemResult(
          restored: cached,
          queued: true,
          alreadyPresent: !cached,
        );
        return;
      }

      final valueToQueue = localValue ?? backupHours;
      var cached = false;
      if (localValue == null) {
        local[day] = backupHours;
        final saved = await prefs.setString(cacheKey, jsonEncode(OtCacheCodec.encodeHours(local)));
        if (!saved) throw StateError('Could not save restored OT cache');
        cached = true;
      }
      queue[path] = <String, dynamic>{
        'operation': 'setIfAbsent',
        'value': valueToQueue,
      };
      _queueRevision++;
      outcome = RestoreItemResult(
        restored: cached,
        queued: true,
        alreadyPresent: !cached,
      );
      if (!_connected) _syncStatus = 'waiting_to_sync';
    }, userId: userId);
    if (_connected && _auth.currentUser?.uid == userId) {
      unawaited(syncPendingWrites());
    }
    return outcome;
  }

  static Future<void> _reconcileRestoredOTCache(
    String userId,
    String path,
    Object? queuedValue,
    Object? cloudValue,
  ) async {
    final segments = path.split('/');
    if (segments.length != 5 ||
        segments[0] != 'users' ||
        segments[1] != userId ||
        segments[2] != 'ot') {
      return;
    }

    final monthParts = segments[3].split('_');
    if (monthParts.length != 2) return;
    final year = int.tryParse(monthParts[0]);
    final month = int.tryParse(monthParts[1]);
    final day = int.tryParse(segments[4]);
    final cloudHours = double.tryParse(cloudValue?.toString() ?? '');
    if (year == null ||
        month == null ||
        day == null ||
        cloudHours == null ||
        !OtEntryValidator.isValidDate(year, month, day) ||
        !OtEntryValidator.isValidHours(cloudHours) ||
        cloudHours <= 0) {
      return;
    }

    await _withQueueLock<void>((queue, preferences) async {
      if (_auth.currentUser?.uid != userId) return;
      final cacheKey = _cacheKey(segments[3], userId);
      final raw = preferences.getString(cacheKey);
      if (raw == null || raw.isEmpty) return;

      final local = OtCacheCodec.decodeHours(
        jsonDecode(raw),
        year: year,
        month: month,
      );
      if (!OtRestoreReconciler.shouldAdoptCloudValue(
        cachedValue: local[day],
        queuedValue: queuedValue,
        cloudValue: cloudHours,
      )) {
        return;
      }

      local[day] = cloudHours;
      final saved = await preferences.setString(
        cacheKey,
        jsonEncode(OtCacheCodec.encodeHours(local)),
      );
      if (!saved) {
        throw StateError('Could not reconcile restored OT cache');
      }
    }, userId: userId);
  }

  static Future<void> _reconcileRestoredProfileCache(
    String userId,
    String path,
    Object? queuedValue,
    Object? cloudValue,
  ) async {
    const allowed = {'name', 'idNo', 'basic', 'allowance', 'rate', 'email'};
    final prefix = 'users/$userId/profile/';
    if (!path.startsWith(prefix) || cloudValue == null) return;

    final field = path.substring(prefix.length);
    if (!allowed.contains(field)) return;
    final expectedQueuedValue =
        _validatedCloudProfileField(field, queuedValue);
    final authoritativeValue =
        _validatedCloudProfileField(field, cloudValue);
    if (expectedQueuedValue == null || authoritativeValue == null) return;

    await _withQueueLock<void>((queue, prefs) async {
      if (_auth.currentUser?.uid != userId) return;
      final raw = prefs.getString(_profileKey(userId));
      if (raw == null || raw.isEmpty) return;

      final local = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final cachedValue = _validatedCloudProfileField(field, local[field]);
      if (!ProfileRestoreReconciler.shouldAdoptCloudValue(
        cachedValue: cachedValue,
        queuedValue: expectedQueuedValue,
        cloudValue: authoritativeValue,
      )) {
        return;
      }

      local[field] = authoritativeValue;
      if (!await prefs.setString(_profileKey(userId), jsonEncode(local))) {
        throw StateError('Could not reconcile restored profile cache');
      }
    }, userId: userId);
  }

  static Future<void> _reconcileRestoredSettingsCache(
    String userId,
    String path,
    Object? queuedValue,
    Object? cloudValue,
  ) async {
    final targetPathPrefix =
        'users/' + userId + '/settings/monthlyTargets/';
    if (path.startsWith(targetPathPrefix)) {
      final month = path.substring(targetPathPrefix.length);
      if (!RegExp(r'^(19\d{2}|20\d{2}|21\d{2})_(0[1-9]|1[0-2])$')
          .hasMatch(month)) {
        return;
      }

      await _withQueueLock<void>((queue, prefs) async {
        if (_auth.currentUser?.uid != userId) return;
        final key = 'ot_target_' + userId + '_' + month;
        final localValue = prefs.getDouble(key);
        final cloudTarget = SettingsRestoreReconciler.authoritativeTargetValue(
          cachedValue: localValue,
          queuedValue: queuedValue,
          cloudValue: cloudValue,
        );
        if (cloudTarget == null || localValue == cloudTarget) return;
        if (!await prefs.setDouble(key, cloudTarget)) {
          throw StateError('Could not reconcile restored monthly target');
        }
      }, userId: userId);
      return;
    }

    final holidayPrefix = 'users/' + userId + '/settings/holidays/';
    if (!path.startsWith(holidayPrefix)) return;
    final parts = path.substring(holidayPrefix.length).split('/');
    if (parts.length != 2) return;
    final month = parts[0];
    final date = parts[1];
    if (!RegExp(r'^(19\d{2}|20\d{2}|21\d{2})_(0[1-9]|1[0-2])$')
            .hasMatch(month) ||
        !RegExp(r'^(19|20|21)\d{2}_(0[1-9]|1[0-2])_(0[1-9]|[12]\d|3[01])$')
            .hasMatch(date) ||
        date.substring(0, 7) != month ||
        queuedValue != true ||
        cloudValue is! bool) {
      return;
    }
    final dateParts = date.split('_').map(int.parse).toList();
    final parsedDate = DateTime(dateParts[0], dateParts[1], dateParts[2]);
    if (parsedDate.year != dateParts[0] ||
        parsedDate.month != dateParts[1] ||
        parsedDate.day != dateParts[2]) {
      return;
    }

    await _withQueueLock<void>((queue, prefs) async {
      if (_auth.currentUser?.uid != userId) return;
      final key = 'ot_holidays_' + userId;
      final values = (prefs.getStringList(key) ?? <String>[]).toSet();
      if (!SettingsRestoreReconciler.shouldRemoveHoliday(
        localContains: values.contains(date),
        queuedValue: queuedValue,
        cloudValue: cloudValue,
      )) {
        return;
      }
      values.remove(date);
      if (!await prefs.setStringList(key, values.toList())) {
        throw StateError('Could not reconcile restored holiday cache');
      }
    }, userId: userId);
  }

  /// Restore only a missing field. Existing cloud values win over backup data.
  /// The result distinguishes a local restore from a queued cloud write.
  static Future<RestoreItemResult> queueRestoreProfileField(
    String field,
    Object value,
  ) async {
    const allowed = {'name', 'idNo', 'basic', 'allowance', 'rate', 'email'};
    if (!allowed.contains(field)) {
      throw ArgumentError.value(field, 'field', 'Unsupported profile field');
    }
    final userId = _auth.currentUser?.uid;
    if (userId == null) throw StateError('No authenticated account');
    final path = 'users/$userId/profile/$field';

    var cloudReadable = false;
    var cloudExists = false;
    Object? cloudValue;
    if (_connected) {
      try {
        final snapshot = await _db.ref(path).get().timeout(const Duration(seconds: 8));
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        cloudReadable = true;
        cloudExists = snapshot.exists;
        cloudValue = snapshot.value;
      } catch (error) {
        if (_auth.currentUser?.uid != userId) rethrow;
        if (_connected) {
          throw StateError('Cannot verify existing cloud profile field $field: $error');
        }
      }
    }

    var outcome = const RestoreItemResult();
    await _withQueueLock<void>((queue, prefs) async {
      if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
      final cacheKey = _profileKey(userId);
      final raw = prefs.getString(cacheKey);
      Map<String, dynamic> local = {};
      if (raw != null && raw.isNotEmpty) {
        try {
          local = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        } catch (_) {
          throw StateError('Local profile cache is malformed; preserve it and recover before restore');
        }
      }

      final current = local[field];
      final currentIsValid = _validatedCloudProfileField(field, current) != null;
      final missing = current == null ||
          (current is String && current.trim().isEmpty) ||
          !currentIsValid;
      // A whole-profile save represents a newer user edit. Do not layer a
      // backup field restore over that pending profile update.
      if (queue.containsKey('users/$userId/profile')) {
        outcome = const RestoreItemResult(skipped: true);
        return;
      }
      if (queue.containsKey(path)) {
        final pending = queue[path];
        if (pending is! Map || pending['operation'] != 'setIfAbsent') {
          outcome = const RestoreItemResult(skipped: true);
          return;
        }
        final pendingValue =
            _validatedCloudProfileField(field, pending['value']);
        if (pendingValue == null) {
          outcome = const RestoreItemResult(skipped: true);
          return;
        }
        var cached = false;
        if (missing) {
          local[field] = pendingValue;
          if (!await prefs.setString(cacheKey, jsonEncode(local))) {
            throw StateError('Could not recover pending restored profile field $field');
          }
          cached = true;
        }
        outcome = RestoreItemResult(
          restored: cached,
          queued: true,
          alreadyPresent: !cached,
        );
        return;
      }

      if (cloudReadable && cloudExists) {
        final authoritativeValue =
            _validatedCloudProfileField(field, cloudValue);
        if (authoritativeValue == null) {
          outcome = const RestoreItemResult(skipped: true);
          return;
        }
        if (current != authoritativeValue) {
          local[field] = authoritativeValue;
          if (!await prefs.setString(cacheKey, jsonEncode(local))) {
            throw StateError('Could not reconcile cloud profile field $field');
          }
          outcome = const RestoreItemResult(restored: true);
        } else {
          outcome = const RestoreItemResult(alreadyPresent: true);
        }
        return;
      }

      final queuedValue = missing ? value : current;
      var cached = false;
      if (missing) {
        local[field] = value;
        if (!await prefs.setString(cacheKey, jsonEncode(local))) {
          throw StateError('Could not save restored profile cache');
        }
        cached = true;
      }
      queue[path] = {'operation': 'setIfAbsent', 'value': queuedValue};
      _queueRevision++;
      outcome = RestoreItemResult(
        restored: cached,
        queued: true,
        alreadyPresent: !cached,
      );
      if (!_connected) _syncStatus = 'waiting_to_sync';
    }, userId: userId);

    if (_connected && _auth.currentUser?.uid == userId) {
      unawaited(syncPendingWrites());
    }
    return outcome;
  }

  static Future<void> resetMonth(int year, int month) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return;
    if (year < 1900 || year > 2100 || month < 1 || month > 12) {
      throw ArgumentError('Invalid OT month');
    }
    final key = _monthKey(year, month);
    final path = 'users/$userId/ot/$key';
    await _withQueueLock<void>((queue, prefs) async {
      if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
      await prefs.remove(_cacheKey(key, userId));
      queue.removeWhere(
        (queuedPath, _) => queuedPath == path || queuedPath.startsWith('$path/'),
      );
      queue[path] = <String, dynamic>{'operation': 'remove', 'value': null};
      _queueRevision++;
    }, userId: userId);
    if (_connected && _auth.currentUser?.uid == userId) {
      unawaited(syncPendingWrites());
    }
  }

  static Future<String> saveProfilePhoto(File source) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) throw StateError('লগইন ছাড়া ছবি সংরক্ষণ করা যাবে না');
    final appDirectory = await getApplicationDocumentsDirectory();
    final photoDirectory = Directory('${appDirectory.path}/ot_diary/profile_photos');
    await photoDirectory.create(recursive: true);
    final fileSize = await source.length();
    final header = await source.openRead(0, 12).expand((chunk) => chunk).toList();
    final extension = ProfilePhotoValidator.detectExtension(header, fileSize);
    if (extension == null) {
      throw const FormatException(
        'Profile photo must be a valid JPEG/PNG/WebP file smaller than 5 MiB',
      );
    }
    final destination = File(
      '${photoDirectory.path}/avatar_${userId}_${DateTime.now().microsecondsSinceEpoch}.$extension',
    );
    if (await destination.exists()) await destination.delete();
    await source.copy(destination.path);
    if (_auth.currentUser?.uid != userId) {
      await destination.delete();
      throw StateError('Account changed before photo could be queued');
    }
    try {
      await _withQueueLock<void>((queue, prefs) async {
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        final pathSaved = await prefs.setString(_photoPathKey(userId), destination.path);
        final queueSaved = await prefs.setString(_pendingPhotoKey(userId), destination.path);
        if (!pathSaved || !queueSaved) {
          throw StateError('Could not persist profile photo queue');
        }
      }, userId: userId);
    } catch (_) {
      if (await destination.exists()) await destination.delete();
      rethrow;
    }
    _syncRecoveryUid = null;
    _queueRevision++;
    if (_connected && _auth.currentUser?.uid == userId) {
      unawaited(syncPendingWrites());
    } else {
      _syncStatus = 'waiting_to_sync';
    }
    return destination.path;
  }

  static Future<String?> getLocalProfilePhotoPath() async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return null;
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(_photoPathKey(userId));
    if (path == null || path.isEmpty || _auth.currentUser?.uid != userId) return null;
    if (!await File(path).exists()) return null;
    return path;
  }

  static Future<void> onLogout() async {
    // Do not clear user-specific offline caches or pending writes on logout.
    await syncPendingWrites();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('last_session');
  }

  static Future<Map<String, dynamic>> exportAllData() async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return <String, dynamic>{};

    final profile = await getProfile();
    if (_auth.currentUser?.uid != userId) throw StateError('Account changed');

    final prefs = await SharedPreferences.getInstance();
    final localOt = <String, Map<String, double>>{};
    final cachePrefix = 'ot_${userId}_';
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(cachePrefix)) continue;
      final monthKey = key.substring(cachePrefix.length);
      if (!RegExp(r'^\d{4}_(0[1-9]|1[0-2])$').hasMatch(monthKey)) continue;
      final raw = prefs.getString(key);
      if (raw == null) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final parts = monthKey.split('_');
          final year = int.parse(parts[0]);
          final month = int.parse(parts[1]);
          final normalized = OtCacheCodec.decodeHours(
            decoded,
            year: year,
            month: month,
          );
          localOt[monthKey] = normalized.map((day, hours) => MapEntry(day.toString(), hours));
        }
      } catch (_) {
        // Keep other valid months in the backup when one cache entry is corrupt.
      }
    }

    final pendingQueue = await _withQueueLock<Map<String, dynamic>>(
      (queue, preferences) async => Map<String, dynamic>.from(queue),
      userId: userId,
    );
    if (_auth.currentUser?.uid != userId) throw StateError('Account changed');

    Map<String, dynamic> cloudUser = <String, dynamic>{};
    var cloudReadSucceeded = false;
    var exportWarning = '';
    if (_connected) {
      try {
        final snapshot = await _db.ref('users/$userId').get().timeout(const Duration(seconds: 8));
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        if (snapshot.exists && snapshot.value is Map) {
          cloudUser = Map<String, dynamic>.from(snapshot.value as Map);
        }
        cloudReadSucceeded = true;
      } catch (error) {
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        exportWarning = 'Cloud data could not be confirmed; local cache was used.';
      }
    } else {
      exportWarning = 'Device is offline; local cached OT data was exported.';
    }

    final ot = OtBackupMerger.merge(
      cloudOt: cloudUser['ot'],
      localOt: localOt,
      pendingQueue: pendingQueue,
      userId: userId,
    );
    if (_auth.currentUser?.uid != userId) throw StateError('Account changed');

    return <String, dynamic>{
      'profile': profile?.toMap(),
      'ot': ot,
      'exportedAt': DateTime.now().toIso8601String(),
      'offlineCacheAvailable': prefs.getString(_profileKey(userId)) != null ||
          localOt.isNotEmpty,
      'otSource': cloudReadSucceeded ? 'cloud_with_pending_changes' : 'local_cache',
      'exportWarnings': exportWarning.isEmpty ? <String>[] : <String>[exportWarning],
    };
  }

  static Future<void> importData(Map<String, dynamic> data) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return;

    // Merge month/day entries individually; never replace the whole OT node.
    final rawOt = data['ot'];
    if (rawOt is! Map) return;

    for (final monthEntry in rawOt.entries) {
      final monthKey = monthEntry.key.toString();
      if (monthEntry.value is! Map) continue;

      final days = Map<dynamic, dynamic>.from(monthEntry.value as Map);
      for (final dayEntry in days.entries) {
        final day = int.tryParse(dayEntry.key.toString());
        final hours = dayEntry.value is num
            ? (dayEntry.value as num).toDouble()
            : double.tryParse(dayEntry.value.toString());
        if (day == null || hours == null) continue;

        final parts = monthKey.split('_');
        if (parts.length != 2) continue;
        final year = int.tryParse(parts[0]);
        final month = int.tryParse(parts[1]);
        if (year == null || month == null) continue;

        OtEntryValidator.validate(year, month, day, hours);
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed during import');
        await saveOTDay(year, month, day, hours, userId: userId);
      }
    }
  }

  static Stream<Map<int, double>> streamMonthData(
    int year,
    int month,
  ) {
    if (!isLoggedIn) return Stream.value(<int, double>{});

    final key = _monthKey(year, month);
    return _db.ref('users/$uid/ot/$key').onValue.map(
      (event) => OtCacheCodec.decodeHours(event.snapshot.value),
    );
  }
}
)
          .hasMatch(month)) {
        return;
      }

      await _withQueueLock<void>((queue, prefs) async {
        if (_auth.currentUser?.uid != userId) return;
        final key = 'ot_target_${userId}_$month';
        final localValue = prefs.getDouble(key);
        final cloudTarget = SettingsRestoreReconciler.authoritativeTargetValue(
          cachedValue: localValue,
          queuedValue: queuedValue,
          cloudValue: cloudValue,
        );
        if (cloudTarget == null || localValue == cloudTarget) return;
        if (!await prefs.setDouble(key, cloudTarget)) {
          throw StateError('Could not reconcile restored monthly target');
        }
      }, userId: userId);
      return;
    }

    final holidayPrefix = 'users/$userId/settings/holidays/';
    if (!path.startsWith(holidayPrefix)) return;
    final parts = path.substring(holidayPrefix.length).split('/');
    if (parts.length != 2) return;
    final month = parts[0];
    final date = parts[1];
    if (!RegExp(r'^(19\\d{2}|20\\d{2}|21\\d{2})_(0[1-9]|1[0-2])
  /// The result distinguishes a local restore from a queued cloud write.
  static Future<RestoreItemResult> queueRestoreProfileField(
    String field,
    Object value,
  ) async {
    const allowed = {'name', 'idNo', 'basic', 'allowance', 'rate', 'email'};
    if (!allowed.contains(field)) {
      throw ArgumentError.value(field, 'field', 'Unsupported profile field');
    }
    final userId = _auth.currentUser?.uid;
    if (userId == null) throw StateError('No authenticated account');
    final path = 'users/$userId/profile/$field';

    var cloudReadable = false;
    var cloudExists = false;
    Object? cloudValue;
    if (_connected) {
      try {
        final snapshot = await _db.ref(path).get().timeout(const Duration(seconds: 8));
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        cloudReadable = true;
        cloudExists = snapshot.exists;
        cloudValue = snapshot.value;
      } catch (error) {
        if (_auth.currentUser?.uid != userId) rethrow;
        if (_connected) {
          throw StateError('Cannot verify existing cloud profile field $field: $error');
        }
      }
    }

    var outcome = const RestoreItemResult();
    await _withQueueLock<void>((queue, prefs) async {
      if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
      final cacheKey = _profileKey(userId);
      final raw = prefs.getString(cacheKey);
      Map<String, dynamic> local = {};
      if (raw != null && raw.isNotEmpty) {
        try {
          local = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        } catch (_) {
          throw StateError('Local profile cache is malformed; preserve it and recover before restore');
        }
      }

      final current = local[field];
      final currentIsValid = _validatedCloudProfileField(field, current) != null;
      final missing = current == null ||
          (current is String && current.trim().isEmpty) ||
          !currentIsValid;
      // A whole-profile save represents a newer user edit. Do not layer a
      // backup field restore over that pending profile update.
      if (queue.containsKey('users/$userId/profile')) {
        outcome = const RestoreItemResult(skipped: true);
        return;
      }
      if (queue.containsKey(path)) {
        final pending = queue[path];
        if (pending is! Map || pending['operation'] != 'setIfAbsent') {
          outcome = const RestoreItemResult(skipped: true);
          return;
        }
        final pendingValue =
            _validatedCloudProfileField(field, pending['value']);
        if (pendingValue == null) {
          outcome = const RestoreItemResult(skipped: true);
          return;
        }
        var cached = false;
        if (missing) {
          local[field] = pendingValue;
          if (!await prefs.setString(cacheKey, jsonEncode(local))) {
            throw StateError('Could not recover pending restored profile field $field');
          }
          cached = true;
        }
        outcome = RestoreItemResult(
          restored: cached,
          queued: true,
          alreadyPresent: !cached,
        );
        return;
      }

      if (cloudReadable && cloudExists) {
        final authoritativeValue =
            _validatedCloudProfileField(field, cloudValue);
        if (authoritativeValue == null) {
          outcome = const RestoreItemResult(skipped: true);
          return;
        }
        if (current != authoritativeValue) {
          local[field] = authoritativeValue;
          if (!await prefs.setString(cacheKey, jsonEncode(local))) {
            throw StateError('Could not reconcile cloud profile field $field');
          }
          outcome = const RestoreItemResult(restored: true);
        } else {
          outcome = const RestoreItemResult(alreadyPresent: true);
        }
        return;
      }

      final queuedValue = missing ? value : current;
      var cached = false;
      if (missing) {
        local[field] = value;
        if (!await prefs.setString(cacheKey, jsonEncode(local))) {
          throw StateError('Could not save restored profile cache');
        }
        cached = true;
      }
      queue[path] = {'operation': 'setIfAbsent', 'value': queuedValue};
      _queueRevision++;
      outcome = RestoreItemResult(
        restored: cached,
        queued: true,
        alreadyPresent: !cached,
      );
      if (!_connected) _syncStatus = 'waiting_to_sync';
    }, userId: userId);

    if (_connected && _auth.currentUser?.uid == userId) {
      unawaited(syncPendingWrites());
    }
    return outcome;
  }

  static Future<void> resetMonth(int year, int month) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return;
    if (year < 1900 || year > 2100 || month < 1 || month > 12) {
      throw ArgumentError('Invalid OT month');
    }
    final key = _monthKey(year, month);
    final path = 'users/$userId/ot/$key';
    await _withQueueLock<void>((queue, prefs) async {
      if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
      await prefs.remove(_cacheKey(key, userId));
      queue.removeWhere(
        (queuedPath, _) => queuedPath == path || queuedPath.startsWith('$path/'),
      );
      queue[path] = <String, dynamic>{'operation': 'remove', 'value': null};
      _queueRevision++;
    }, userId: userId);
    if (_connected && _auth.currentUser?.uid == userId) {
      unawaited(syncPendingWrites());
    }
  }

  static Future<String> saveProfilePhoto(File source) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) throw StateError('লগইন ছাড়া ছবি সংরক্ষণ করা যাবে না');
    final appDirectory = await getApplicationDocumentsDirectory();
    final photoDirectory = Directory('${appDirectory.path}/ot_diary/profile_photos');
    await photoDirectory.create(recursive: true);
    final fileSize = await source.length();
    final header = await source.openRead(0, 12).expand((chunk) => chunk).toList();
    final extension = ProfilePhotoValidator.detectExtension(header, fileSize);
    if (extension == null) {
      throw const FormatException(
        'Profile photo must be a valid JPEG/PNG/WebP file smaller than 5 MiB',
      );
    }
    final destination = File(
      '${photoDirectory.path}/avatar_${userId}_${DateTime.now().microsecondsSinceEpoch}.$extension',
    );
    if (await destination.exists()) await destination.delete();
    await source.copy(destination.path);
    if (_auth.currentUser?.uid != userId) {
      await destination.delete();
      throw StateError('Account changed before photo could be queued');
    }
    try {
      await _withQueueLock<void>((queue, prefs) async {
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        final pathSaved = await prefs.setString(_photoPathKey(userId), destination.path);
        final queueSaved = await prefs.setString(_pendingPhotoKey(userId), destination.path);
        if (!pathSaved || !queueSaved) {
          throw StateError('Could not persist profile photo queue');
        }
      }, userId: userId);
    } catch (_) {
      if (await destination.exists()) await destination.delete();
      rethrow;
    }
    _syncRecoveryUid = null;
    _queueRevision++;
    if (_connected && _auth.currentUser?.uid == userId) {
      unawaited(syncPendingWrites());
    } else {
      _syncStatus = 'waiting_to_sync';
    }
    return destination.path;
  }

  static Future<String?> getLocalProfilePhotoPath() async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return null;
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(_photoPathKey(userId));
    if (path == null || path.isEmpty || _auth.currentUser?.uid != userId) return null;
    if (!await File(path).exists()) return null;
    return path;
  }

  static Future<void> onLogout() async {
    // Do not clear user-specific offline caches or pending writes on logout.
    await syncPendingWrites();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('last_session');
  }

  static Future<Map<String, dynamic>> exportAllData() async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return <String, dynamic>{};

    final profile = await getProfile();
    if (_auth.currentUser?.uid != userId) throw StateError('Account changed');

    final prefs = await SharedPreferences.getInstance();
    final localOt = <String, Map<String, double>>{};
    final cachePrefix = 'ot_${userId}_';
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(cachePrefix)) continue;
      final monthKey = key.substring(cachePrefix.length);
      if (!RegExp(r'^\d{4}_(0[1-9]|1[0-2])$').hasMatch(monthKey)) continue;
      final raw = prefs.getString(key);
      if (raw == null) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final parts = monthKey.split('_');
          final year = int.parse(parts[0]);
          final month = int.parse(parts[1]);
          final normalized = OtCacheCodec.decodeHours(
            decoded,
            year: year,
            month: month,
          );
          localOt[monthKey] = normalized.map((day, hours) => MapEntry(day.toString(), hours));
        }
      } catch (_) {
        // Keep other valid months in the backup when one cache entry is corrupt.
      }
    }

    final pendingQueue = await _withQueueLock<Map<String, dynamic>>(
      (queue, preferences) async => Map<String, dynamic>.from(queue),
      userId: userId,
    );
    if (_auth.currentUser?.uid != userId) throw StateError('Account changed');

    Map<String, dynamic> cloudUser = <String, dynamic>{};
    var cloudReadSucceeded = false;
    var exportWarning = '';
    if (_connected) {
      try {
        final snapshot = await _db.ref('users/$userId').get().timeout(const Duration(seconds: 8));
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        if (snapshot.exists && snapshot.value is Map) {
          cloudUser = Map<String, dynamic>.from(snapshot.value as Map);
        }
        cloudReadSucceeded = true;
      } catch (error) {
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        exportWarning = 'Cloud data could not be confirmed; local cache was used.';
      }
    } else {
      exportWarning = 'Device is offline; local cached OT data was exported.';
    }

    final ot = OtBackupMerger.merge(
      cloudOt: cloudUser['ot'],
      localOt: localOt,
      pendingQueue: pendingQueue,
      userId: userId,
    );
    if (_auth.currentUser?.uid != userId) throw StateError('Account changed');

    return <String, dynamic>{
      'profile': profile?.toMap(),
      'ot': ot,
      'exportedAt': DateTime.now().toIso8601String(),
      'offlineCacheAvailable': prefs.getString(_profileKey(userId)) != null ||
          localOt.isNotEmpty,
      'otSource': cloudReadSucceeded ? 'cloud_with_pending_changes' : 'local_cache',
      'exportWarnings': exportWarning.isEmpty ? <String>[] : <String>[exportWarning],
    };
  }

  static Future<void> importData(Map<String, dynamic> data) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return;

    // Merge month/day entries individually; never replace the whole OT node.
    final rawOt = data['ot'];
    if (rawOt is! Map) return;

    for (final monthEntry in rawOt.entries) {
      final monthKey = monthEntry.key.toString();
      if (monthEntry.value is! Map) continue;

      final days = Map<dynamic, dynamic>.from(monthEntry.value as Map);
      for (final dayEntry in days.entries) {
        final day = int.tryParse(dayEntry.key.toString());
        final hours = dayEntry.value is num
            ? (dayEntry.value as num).toDouble()
            : double.tryParse(dayEntry.value.toString());
        if (day == null || hours == null) continue;

        final parts = monthKey.split('_');
        if (parts.length != 2) continue;
        final year = int.tryParse(parts[0]);
        final month = int.tryParse(parts[1]);
        if (year == null || month == null) continue;

        OtEntryValidator.validate(year, month, day, hours);
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed during import');
        await saveOTDay(year, month, day, hours, userId: userId);
      }
    }
  }

  static Stream<Map<int, double>> streamMonthData(
    int year,
    int month,
  ) {
    if (!isLoggedIn) return Stream.value(<int, double>{});

    final key = _monthKey(year, month);
    return _db.ref('users/$uid/ot/$key').onValue.map(
      (event) => OtCacheCodec.decodeHours(event.snapshot.value),
    );
  }
}
)
            .hasMatch(month) ||
        !RegExp(r'^(19|20|21)\\d{2}_(0[1-9]|1[0-2])_(0[1-9]|[12]\\d|3[01])
  /// The result distinguishes a local restore from a queued cloud write.
  static Future<RestoreItemResult> queueRestoreProfileField(
    String field,
    Object value,
  ) async {
    const allowed = {'name', 'idNo', 'basic', 'allowance', 'rate', 'email'};
    if (!allowed.contains(field)) {
      throw ArgumentError.value(field, 'field', 'Unsupported profile field');
    }
    final userId = _auth.currentUser?.uid;
    if (userId == null) throw StateError('No authenticated account');
    final path = 'users/$userId/profile/$field';

    var cloudReadable = false;
    var cloudExists = false;
    Object? cloudValue;
    if (_connected) {
      try {
        final snapshot = await _db.ref(path).get().timeout(const Duration(seconds: 8));
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        cloudReadable = true;
        cloudExists = snapshot.exists;
        cloudValue = snapshot.value;
      } catch (error) {
        if (_auth.currentUser?.uid != userId) rethrow;
        if (_connected) {
          throw StateError('Cannot verify existing cloud profile field $field: $error');
        }
      }
    }

    var outcome = const RestoreItemResult();
    await _withQueueLock<void>((queue, prefs) async {
      if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
      final cacheKey = _profileKey(userId);
      final raw = prefs.getString(cacheKey);
      Map<String, dynamic> local = {};
      if (raw != null && raw.isNotEmpty) {
        try {
          local = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        } catch (_) {
          throw StateError('Local profile cache is malformed; preserve it and recover before restore');
        }
      }

      final current = local[field];
      final currentIsValid = _validatedCloudProfileField(field, current) != null;
      final missing = current == null ||
          (current is String && current.trim().isEmpty) ||
          !currentIsValid;
      // A whole-profile save represents a newer user edit. Do not layer a
      // backup field restore over that pending profile update.
      if (queue.containsKey('users/$userId/profile')) {
        outcome = const RestoreItemResult(skipped: true);
        return;
      }
      if (queue.containsKey(path)) {
        final pending = queue[path];
        if (pending is! Map || pending['operation'] != 'setIfAbsent') {
          outcome = const RestoreItemResult(skipped: true);
          return;
        }
        final pendingValue =
            _validatedCloudProfileField(field, pending['value']);
        if (pendingValue == null) {
          outcome = const RestoreItemResult(skipped: true);
          return;
        }
        var cached = false;
        if (missing) {
          local[field] = pendingValue;
          if (!await prefs.setString(cacheKey, jsonEncode(local))) {
            throw StateError('Could not recover pending restored profile field $field');
          }
          cached = true;
        }
        outcome = RestoreItemResult(
          restored: cached,
          queued: true,
          alreadyPresent: !cached,
        );
        return;
      }

      if (cloudReadable && cloudExists) {
        final authoritativeValue =
            _validatedCloudProfileField(field, cloudValue);
        if (authoritativeValue == null) {
          outcome = const RestoreItemResult(skipped: true);
          return;
        }
        if (current != authoritativeValue) {
          local[field] = authoritativeValue;
          if (!await prefs.setString(cacheKey, jsonEncode(local))) {
            throw StateError('Could not reconcile cloud profile field $field');
          }
          outcome = const RestoreItemResult(restored: true);
        } else {
          outcome = const RestoreItemResult(alreadyPresent: true);
        }
        return;
      }

      final queuedValue = missing ? value : current;
      var cached = false;
      if (missing) {
        local[field] = value;
        if (!await prefs.setString(cacheKey, jsonEncode(local))) {
          throw StateError('Could not save restored profile cache');
        }
        cached = true;
      }
      queue[path] = {'operation': 'setIfAbsent', 'value': queuedValue};
      _queueRevision++;
      outcome = RestoreItemResult(
        restored: cached,
        queued: true,
        alreadyPresent: !cached,
      );
      if (!_connected) _syncStatus = 'waiting_to_sync';
    }, userId: userId);

    if (_connected && _auth.currentUser?.uid == userId) {
      unawaited(syncPendingWrites());
    }
    return outcome;
  }

  static Future<void> resetMonth(int year, int month) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return;
    if (year < 1900 || year > 2100 || month < 1 || month > 12) {
      throw ArgumentError('Invalid OT month');
    }
    final key = _monthKey(year, month);
    final path = 'users/$userId/ot/$key';
    await _withQueueLock<void>((queue, prefs) async {
      if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
      await prefs.remove(_cacheKey(key, userId));
      queue.removeWhere(
        (queuedPath, _) => queuedPath == path || queuedPath.startsWith('$path/'),
      );
      queue[path] = <String, dynamic>{'operation': 'remove', 'value': null};
      _queueRevision++;
    }, userId: userId);
    if (_connected && _auth.currentUser?.uid == userId) {
      unawaited(syncPendingWrites());
    }
  }

  static Future<String> saveProfilePhoto(File source) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) throw StateError('লগইন ছাড়া ছবি সংরক্ষণ করা যাবে না');
    final appDirectory = await getApplicationDocumentsDirectory();
    final photoDirectory = Directory('${appDirectory.path}/ot_diary/profile_photos');
    await photoDirectory.create(recursive: true);
    final fileSize = await source.length();
    final header = await source.openRead(0, 12).expand((chunk) => chunk).toList();
    final extension = ProfilePhotoValidator.detectExtension(header, fileSize);
    if (extension == null) {
      throw const FormatException(
        'Profile photo must be a valid JPEG/PNG/WebP file smaller than 5 MiB',
      );
    }
    final destination = File(
      '${photoDirectory.path}/avatar_${userId}_${DateTime.now().microsecondsSinceEpoch}.$extension',
    );
    if (await destination.exists()) await destination.delete();
    await source.copy(destination.path);
    if (_auth.currentUser?.uid != userId) {
      await destination.delete();
      throw StateError('Account changed before photo could be queued');
    }
    try {
      await _withQueueLock<void>((queue, prefs) async {
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        final pathSaved = await prefs.setString(_photoPathKey(userId), destination.path);
        final queueSaved = await prefs.setString(_pendingPhotoKey(userId), destination.path);
        if (!pathSaved || !queueSaved) {
          throw StateError('Could not persist profile photo queue');
        }
      }, userId: userId);
    } catch (_) {
      if (await destination.exists()) await destination.delete();
      rethrow;
    }
    _syncRecoveryUid = null;
    _queueRevision++;
    if (_connected && _auth.currentUser?.uid == userId) {
      unawaited(syncPendingWrites());
    } else {
      _syncStatus = 'waiting_to_sync';
    }
    return destination.path;
  }

  static Future<String?> getLocalProfilePhotoPath() async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return null;
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(_photoPathKey(userId));
    if (path == null || path.isEmpty || _auth.currentUser?.uid != userId) return null;
    if (!await File(path).exists()) return null;
    return path;
  }

  static Future<void> onLogout() async {
    // Do not clear user-specific offline caches or pending writes on logout.
    await syncPendingWrites();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('last_session');
  }

  static Future<Map<String, dynamic>> exportAllData() async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return <String, dynamic>{};

    final profile = await getProfile();
    if (_auth.currentUser?.uid != userId) throw StateError('Account changed');

    final prefs = await SharedPreferences.getInstance();
    final localOt = <String, Map<String, double>>{};
    final cachePrefix = 'ot_${userId}_';
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(cachePrefix)) continue;
      final monthKey = key.substring(cachePrefix.length);
      if (!RegExp(r'^\d{4}_(0[1-9]|1[0-2])$').hasMatch(monthKey)) continue;
      final raw = prefs.getString(key);
      if (raw == null) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final parts = monthKey.split('_');
          final year = int.parse(parts[0]);
          final month = int.parse(parts[1]);
          final normalized = OtCacheCodec.decodeHours(
            decoded,
            year: year,
            month: month,
          );
          localOt[monthKey] = normalized.map((day, hours) => MapEntry(day.toString(), hours));
        }
      } catch (_) {
        // Keep other valid months in the backup when one cache entry is corrupt.
      }
    }

    final pendingQueue = await _withQueueLock<Map<String, dynamic>>(
      (queue, preferences) async => Map<String, dynamic>.from(queue),
      userId: userId,
    );
    if (_auth.currentUser?.uid != userId) throw StateError('Account changed');

    Map<String, dynamic> cloudUser = <String, dynamic>{};
    var cloudReadSucceeded = false;
    var exportWarning = '';
    if (_connected) {
      try {
        final snapshot = await _db.ref('users/$userId').get().timeout(const Duration(seconds: 8));
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        if (snapshot.exists && snapshot.value is Map) {
          cloudUser = Map<String, dynamic>.from(snapshot.value as Map);
        }
        cloudReadSucceeded = true;
      } catch (error) {
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        exportWarning = 'Cloud data could not be confirmed; local cache was used.';
      }
    } else {
      exportWarning = 'Device is offline; local cached OT data was exported.';
    }

    final ot = OtBackupMerger.merge(
      cloudOt: cloudUser['ot'],
      localOt: localOt,
      pendingQueue: pendingQueue,
      userId: userId,
    );
    if (_auth.currentUser?.uid != userId) throw StateError('Account changed');

    return <String, dynamic>{
      'profile': profile?.toMap(),
      'ot': ot,
      'exportedAt': DateTime.now().toIso8601String(),
      'offlineCacheAvailable': prefs.getString(_profileKey(userId)) != null ||
          localOt.isNotEmpty,
      'otSource': cloudReadSucceeded ? 'cloud_with_pending_changes' : 'local_cache',
      'exportWarnings': exportWarning.isEmpty ? <String>[] : <String>[exportWarning],
    };
  }

  static Future<void> importData(Map<String, dynamic> data) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return;

    // Merge month/day entries individually; never replace the whole OT node.
    final rawOt = data['ot'];
    if (rawOt is! Map) return;

    for (final monthEntry in rawOt.entries) {
      final monthKey = monthEntry.key.toString();
      if (monthEntry.value is! Map) continue;

      final days = Map<dynamic, dynamic>.from(monthEntry.value as Map);
      for (final dayEntry in days.entries) {
        final day = int.tryParse(dayEntry.key.toString());
        final hours = dayEntry.value is num
            ? (dayEntry.value as num).toDouble()
            : double.tryParse(dayEntry.value.toString());
        if (day == null || hours == null) continue;

        final parts = monthKey.split('_');
        if (parts.length != 2) continue;
        final year = int.tryParse(parts[0]);
        final month = int.tryParse(parts[1]);
        if (year == null || month == null) continue;

        OtEntryValidator.validate(year, month, day, hours);
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed during import');
        await saveOTDay(year, month, day, hours, userId: userId);
      }
    }
  }

  static Stream<Map<int, double>> streamMonthData(
    int year,
    int month,
  ) {
    if (!isLoggedIn) return Stream.value(<int, double>{});

    final key = _monthKey(year, month);
    return _db.ref('users/$uid/ot/$key').onValue.map(
      (event) => OtCacheCodec.decodeHours(event.snapshot.value),
    );
  }
}
)
            .hasMatch(date) ||
        date.substring(0, 7) != month ||
        queuedValue != true ||
        cloudValue is! bool) {
      return;
    }
    final dateParts = date.split('_').map(int.parse).toList();
    final parsedDate = DateTime(dateParts[0], dateParts[1], dateParts[2]);
    if (parsedDate.year != dateParts[0] ||
        parsedDate.month != dateParts[1] ||
        parsedDate.day != dateParts[2]) {
      return;
    }

    await _withQueueLock<void>((queue, prefs) async {
      if (_auth.currentUser?.uid != userId) return;
      final key = 'ot_holidays_$userId';
      final values = (prefs.getStringList(key) ?? <String>[]).toSet();
      if (!SettingsRestoreReconciler.shouldRemoveHoliday(
        localContains: values.contains(date),
        queuedValue: queuedValue,
        cloudValue: cloudValue,
      )) {
        return;
      }
      values.remove(date);
      if (!await prefs.setStringList(key, values.toList())) {
        throw StateError('Could not reconcile restored holiday cache');
      }
    }, userId: userId);
  }

  /// Restore only a missing field. Existing cloud values win over backup data.
  /// The result distinguishes a local restore from a queued cloud write.
  static Future<RestoreItemResult> queueRestoreProfileField(
    String field,
    Object value,
  ) async {
    const allowed = {'name', 'idNo', 'basic', 'allowance', 'rate', 'email'};
    if (!allowed.contains(field)) {
      throw ArgumentError.value(field, 'field', 'Unsupported profile field');
    }
    final userId = _auth.currentUser?.uid;
    if (userId == null) throw StateError('No authenticated account');
    final path = 'users/$userId/profile/$field';

    var cloudReadable = false;
    var cloudExists = false;
    Object? cloudValue;
    if (_connected) {
      try {
        final snapshot = await _db.ref(path).get().timeout(const Duration(seconds: 8));
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        cloudReadable = true;
        cloudExists = snapshot.exists;
        cloudValue = snapshot.value;
      } catch (error) {
        if (_auth.currentUser?.uid != userId) rethrow;
        if (_connected) {
          throw StateError('Cannot verify existing cloud profile field $field: $error');
        }
      }
    }

    var outcome = const RestoreItemResult();
    await _withQueueLock<void>((queue, prefs) async {
      if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
      final cacheKey = _profileKey(userId);
      final raw = prefs.getString(cacheKey);
      Map<String, dynamic> local = {};
      if (raw != null && raw.isNotEmpty) {
        try {
          local = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        } catch (_) {
          throw StateError('Local profile cache is malformed; preserve it and recover before restore');
        }
      }

      final current = local[field];
      final currentIsValid = _validatedCloudProfileField(field, current) != null;
      final missing = current == null ||
          (current is String && current.trim().isEmpty) ||
          !currentIsValid;
      // A whole-profile save represents a newer user edit. Do not layer a
      // backup field restore over that pending profile update.
      if (queue.containsKey('users/$userId/profile')) {
        outcome = const RestoreItemResult(skipped: true);
        return;
      }
      if (queue.containsKey(path)) {
        final pending = queue[path];
        if (pending is! Map || pending['operation'] != 'setIfAbsent') {
          outcome = const RestoreItemResult(skipped: true);
          return;
        }
        final pendingValue =
            _validatedCloudProfileField(field, pending['value']);
        if (pendingValue == null) {
          outcome = const RestoreItemResult(skipped: true);
          return;
        }
        var cached = false;
        if (missing) {
          local[field] = pendingValue;
          if (!await prefs.setString(cacheKey, jsonEncode(local))) {
            throw StateError('Could not recover pending restored profile field $field');
          }
          cached = true;
        }
        outcome = RestoreItemResult(
          restored: cached,
          queued: true,
          alreadyPresent: !cached,
        );
        return;
      }

      if (cloudReadable && cloudExists) {
        final authoritativeValue =
            _validatedCloudProfileField(field, cloudValue);
        if (authoritativeValue == null) {
          outcome = const RestoreItemResult(skipped: true);
          return;
        }
        if (current != authoritativeValue) {
          local[field] = authoritativeValue;
          if (!await prefs.setString(cacheKey, jsonEncode(local))) {
            throw StateError('Could not reconcile cloud profile field $field');
          }
          outcome = const RestoreItemResult(restored: true);
        } else {
          outcome = const RestoreItemResult(alreadyPresent: true);
        }
        return;
      }

      final queuedValue = missing ? value : current;
      var cached = false;
      if (missing) {
        local[field] = value;
        if (!await prefs.setString(cacheKey, jsonEncode(local))) {
          throw StateError('Could not save restored profile cache');
        }
        cached = true;
      }
      queue[path] = {'operation': 'setIfAbsent', 'value': queuedValue};
      _queueRevision++;
      outcome = RestoreItemResult(
        restored: cached,
        queued: true,
        alreadyPresent: !cached,
      );
      if (!_connected) _syncStatus = 'waiting_to_sync';
    }, userId: userId);

    if (_connected && _auth.currentUser?.uid == userId) {
      unawaited(syncPendingWrites());
    }
    return outcome;
  }

  static Future<void> resetMonth(int year, int month) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return;
    if (year < 1900 || year > 2100 || month < 1 || month > 12) {
      throw ArgumentError('Invalid OT month');
    }
    final key = _monthKey(year, month);
    final path = 'users/$userId/ot/$key';
    await _withQueueLock<void>((queue, prefs) async {
      if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
      await prefs.remove(_cacheKey(key, userId));
      queue.removeWhere(
        (queuedPath, _) => queuedPath == path || queuedPath.startsWith('$path/'),
      );
      queue[path] = <String, dynamic>{'operation': 'remove', 'value': null};
      _queueRevision++;
    }, userId: userId);
    if (_connected && _auth.currentUser?.uid == userId) {
      unawaited(syncPendingWrites());
    }
  }

  static Future<String> saveProfilePhoto(File source) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) throw StateError('লগইন ছাড়া ছবি সংরক্ষণ করা যাবে না');
    final appDirectory = await getApplicationDocumentsDirectory();
    final photoDirectory = Directory('${appDirectory.path}/ot_diary/profile_photos');
    await photoDirectory.create(recursive: true);
    final fileSize = await source.length();
    final header = await source.openRead(0, 12).expand((chunk) => chunk).toList();
    final extension = ProfilePhotoValidator.detectExtension(header, fileSize);
    if (extension == null) {
      throw const FormatException(
        'Profile photo must be a valid JPEG/PNG/WebP file smaller than 5 MiB',
      );
    }
    final destination = File(
      '${photoDirectory.path}/avatar_${userId}_${DateTime.now().microsecondsSinceEpoch}.$extension',
    );
    if (await destination.exists()) await destination.delete();
    await source.copy(destination.path);
    if (_auth.currentUser?.uid != userId) {
      await destination.delete();
      throw StateError('Account changed before photo could be queued');
    }
    try {
      await _withQueueLock<void>((queue, prefs) async {
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        final pathSaved = await prefs.setString(_photoPathKey(userId), destination.path);
        final queueSaved = await prefs.setString(_pendingPhotoKey(userId), destination.path);
        if (!pathSaved || !queueSaved) {
          throw StateError('Could not persist profile photo queue');
        }
      }, userId: userId);
    } catch (_) {
      if (await destination.exists()) await destination.delete();
      rethrow;
    }
    _syncRecoveryUid = null;
    _queueRevision++;
    if (_connected && _auth.currentUser?.uid == userId) {
      unawaited(syncPendingWrites());
    } else {
      _syncStatus = 'waiting_to_sync';
    }
    return destination.path;
  }

  static Future<String?> getLocalProfilePhotoPath() async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return null;
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(_photoPathKey(userId));
    if (path == null || path.isEmpty || _auth.currentUser?.uid != userId) return null;
    if (!await File(path).exists()) return null;
    return path;
  }

  static Future<void> onLogout() async {
    // Do not clear user-specific offline caches or pending writes on logout.
    await syncPendingWrites();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('last_session');
  }

  static Future<Map<String, dynamic>> exportAllData() async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return <String, dynamic>{};

    final profile = await getProfile();
    if (_auth.currentUser?.uid != userId) throw StateError('Account changed');

    final prefs = await SharedPreferences.getInstance();
    final localOt = <String, Map<String, double>>{};
    final cachePrefix = 'ot_${userId}_';
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(cachePrefix)) continue;
      final monthKey = key.substring(cachePrefix.length);
      if (!RegExp(r'^\d{4}_(0[1-9]|1[0-2])$').hasMatch(monthKey)) continue;
      final raw = prefs.getString(key);
      if (raw == null) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final parts = monthKey.split('_');
          final year = int.parse(parts[0]);
          final month = int.parse(parts[1]);
          final normalized = OtCacheCodec.decodeHours(
            decoded,
            year: year,
            month: month,
          );
          localOt[monthKey] = normalized.map((day, hours) => MapEntry(day.toString(), hours));
        }
      } catch (_) {
        // Keep other valid months in the backup when one cache entry is corrupt.
      }
    }

    final pendingQueue = await _withQueueLock<Map<String, dynamic>>(
      (queue, preferences) async => Map<String, dynamic>.from(queue),
      userId: userId,
    );
    if (_auth.currentUser?.uid != userId) throw StateError('Account changed');

    Map<String, dynamic> cloudUser = <String, dynamic>{};
    var cloudReadSucceeded = false;
    var exportWarning = '';
    if (_connected) {
      try {
        final snapshot = await _db.ref('users/$userId').get().timeout(const Duration(seconds: 8));
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        if (snapshot.exists && snapshot.value is Map) {
          cloudUser = Map<String, dynamic>.from(snapshot.value as Map);
        }
        cloudReadSucceeded = true;
      } catch (error) {
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed');
        exportWarning = 'Cloud data could not be confirmed; local cache was used.';
      }
    } else {
      exportWarning = 'Device is offline; local cached OT data was exported.';
    }

    final ot = OtBackupMerger.merge(
      cloudOt: cloudUser['ot'],
      localOt: localOt,
      pendingQueue: pendingQueue,
      userId: userId,
    );
    if (_auth.currentUser?.uid != userId) throw StateError('Account changed');

    return <String, dynamic>{
      'profile': profile?.toMap(),
      'ot': ot,
      'exportedAt': DateTime.now().toIso8601String(),
      'offlineCacheAvailable': prefs.getString(_profileKey(userId)) != null ||
          localOt.isNotEmpty,
      'otSource': cloudReadSucceeded ? 'cloud_with_pending_changes' : 'local_cache',
      'exportWarnings': exportWarning.isEmpty ? <String>[] : <String>[exportWarning],
    };
  }

  static Future<void> importData(Map<String, dynamic> data) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return;

    // Merge month/day entries individually; never replace the whole OT node.
    final rawOt = data['ot'];
    if (rawOt is! Map) return;

    for (final monthEntry in rawOt.entries) {
      final monthKey = monthEntry.key.toString();
      if (monthEntry.value is! Map) continue;

      final days = Map<dynamic, dynamic>.from(monthEntry.value as Map);
      for (final dayEntry in days.entries) {
        final day = int.tryParse(dayEntry.key.toString());
        final hours = dayEntry.value is num
            ? (dayEntry.value as num).toDouble()
            : double.tryParse(dayEntry.value.toString());
        if (day == null || hours == null) continue;

        final parts = monthKey.split('_');
        if (parts.length != 2) continue;
        final year = int.tryParse(parts[0]);
        final month = int.tryParse(parts[1]);
        if (year == null || month == null) continue;

        OtEntryValidator.validate(year, month, day, hours);
        if (_auth.currentUser?.uid != userId) throw StateError('Account changed during import');
        await saveOTDay(year, month, day, hours, userId: userId);
      }
    }
  }

  static Stream<Map<int, double>> streamMonthData(
    int year,
    int month,
  ) {
    if (!isLoggedIn) return Stream.value(<int, double>{});

    final key = _monthKey(year, month);
    return _db.ref('users/$uid/ot/$key').onValue.map(
      (event) => OtCacheCodec.decodeHours(event.snapshot.value),
    );
  }
}
