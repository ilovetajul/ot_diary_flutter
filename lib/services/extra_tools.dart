import 'dart:convert';
import 'dart:ui' as ui;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user_profile.dart';
import '../utils/ot_entry_validator.dart';
import '../utils/ot_backup_merger.dart';
import '../utils/backup_settings_merger.dart';
import '../utils/profile_input_validator.dart';
import '../utils/holiday_restore_reconciler.dart';
import '../utils/restore_summary.dart';
import 'database_service.dart';

class ExtraTools {
  static const _channel = MethodChannel('com.otdiary.app/tools');
  static String get account => FirebaseAuth.instance.currentUser!.uid;
  static String monthKey(int year, int month) => '${year}_${month.toString().padLeft(2, '0')}';
  static String dateKey(int year, int month, int day) => '${monthKey(year, month)}_${day.toString().padLeft(2, '0')}';
  static bool validHours(double? value) => OtEntryValidator.isValidHours(value);
  static bool validMonth(String key) => RegExp(r'^(19\d{2}|20\d{2}|21\d{2})_(0[1-9]|1[0-2])$').hasMatch(key);
  static List<String> uniqueValidHolidayDates(Iterable<Object?> values) {
    final dates = <String>{};
    for (final value in values) {
      if (value is String && validHolidayDate(value)) dates.add(value);
    }
    final result = dates.toList()..sort();
    return result;
  }

  static bool validHolidayDate(String value) {
    if (!RegExp(r'^(19|20|21)[0-9]{2}_(0[1-9]|1[0-2])_(0[1-9]|[12][0-9]|3[01])$').hasMatch(value)) {
      return false;
    }
    final parts = value.split('_');
    return OtEntryValidator.isValidDate(
      int.tryParse(parts[0]) ?? 0,
      int.tryParse(parts[1]) ?? 0,
      int.tryParse(parts[2]) ?? 0,
    );
  }

  static int daysIn(String key) {
    final parts = key.split('_');
    return DateTime(int.parse(parts[0]), int.parse(parts[1]) + 1, 0).day;
  }

  static Map<String, double> decodeDays(Object? raw, String month) {
    final result = <String, double>{};
    if (!validMonth(month)) return result;
    void add(Object? k, Object? v) {
      final day = int.tryParse('$k');
      final hours = double.tryParse('$v');
      if (day != null && day >= 1 && day <= daysIn(month) && hours != null && validHours(hours) && hours > 0) {
        result['$day'] = hours;
      }
    }
    if (raw is Map) raw.forEach(add);
    if (raw is List) {
      for (var i = 0; i < raw.length; i++) { add(i, raw[i]); }
    }
    return result;
  }
  static String _targetCloudPath(String uid, int year, int month) =>
      'users/$uid/settings/monthlyTargets/${monthKey(year, month)}';

  static String _holidayCloudPath(String uid, int year, int month, int day) =>
      'users/$uid/settings/holidays/${monthKey(year, month)}/${dateKey(year, month, day)}';

  /// Resolves a monthly target without confusing an unavailable cloud read
  /// with a successfully-read, missing cloud value.
  static double resolveTargetReadValue({
    required bool cloudReadable,
    required bool cloudExists,
    Object? cloudValue,
    double? cachedValue,
  }) {
    bool valid(double? value) =>
        value != null && value.isFinite && value > 0 && value <= 744;

    if (cloudReadable && cloudExists) {
      final parsed = double.tryParse('${cloudValue}');
      if (!valid(parsed)) {
        throw FormatException('Invalid cloud monthly target');
      }
      return parsed!;
    }
    if (valid(cachedValue)) return cachedValue!;
    if (!cloudReadable) {
      throw StateError(
        'Monthly target could not be read from cloud and no valid local cache exists',
      );
    }
    return 120;
  }

  static Future<double> target(int year, int month) async {
    if (year < 1900 || year > 2100 || month < 1 || month > 12) {
      throw ArgumentError('Invalid target month');
    }
    final uid = account;
    final prefs = await SharedPreferences.getInstance();
    final key = 'ot_target_${uid}_${monthKey(year, month)}';
    final cloudRead = await DatabaseService.readCloudSettingResult(
      _targetCloudPath(uid, year, month),
    );
    final cachedValue = prefs.getDouble(key);
    final resolved = resolveTargetReadValue(
      cloudReadable: cloudRead.readable,
      cloudExists: cloudRead.exists,
      cloudValue: cloudRead.value,
      cachedValue: cachedValue,
    );

    if (cloudRead.readable && cloudRead.exists) {
      await prefs.setDouble(key, resolved);
      return resolved;
    }
    if (cachedValue != null && cachedValue.isFinite && cachedValue > 0 &&
        cachedValue <= 744 && cloudRead.readable && !cloudRead.exists) {
      await DatabaseService.queueUserSetting(
        _targetCloudPath(uid, year, month),
        value: resolved,
        onlyIfAbsent: true,
      );
    }
    return resolved;
  }

  static Future<void> setTarget(int year, int month, double hours) async {
    if (year < 1900 || year > 2100 || month < 1 || month > 12 ||
        !hours.isFinite || hours <= 0 || hours > 744) {
      throw ArgumentError('Invalid target');
    }
    final uid = account;
    await DatabaseService.queueUserSetting(
      _targetCloudPath(uid, year, month),
      value: hours,
      localMutation: (prefs) async {
        final saved = await prefs.setDouble(
          'ot_target_${uid}_${monthKey(year, month)}',
          hours,
        );
        if (!saved) {
          throw StateError('Could not save local monthly target');
        }
        return hours;
      },
    );
  }

  static Future<Set<String>> holidays() async {
    final uid = account;
    final prefs = await SharedPreferences.getInstance();
    final localKey = 'ot_holidays_$uid';
    final migrationLocalKey = 'ot_holidays_migrated_$uid';
    final local = (prefs.getStringList(localKey) ?? <String>[]).toSet();

    final cloudRead = await DatabaseService.readCloudSettingResult(
      'users/$uid/settings/holidays',
    );
    if (!cloudRead.readable) return local;

    final migrationRead = await DatabaseService.readCloudSettingResult(
      'users/$uid/settings/holidayMigrationComplete',
    );
    if (!migrationRead.readable) return local;

    final cloud = cloudRead.exists ? cloudRead.value : null;
    final cloudDates = <String>{};
    final cloudDateState = <String, bool>{};
    if (cloud is Map) {
      for (final monthEntry in cloud.entries) {
        final month = '${monthEntry.key}';
        if (!validMonth(month) || monthEntry.value is! Map) continue;
        for (final dateEntry in (monthEntry.value as Map).entries) {
          final date = '${dateEntry.key}';
          final parts = date.split('_');
          final year = parts.length == 3 ? int.tryParse(parts[0]) : null;
          final monthNumber = parts.length == 3 ? int.tryParse(parts[1]) : null;
          final day = parts.length == 3 ? int.tryParse(parts[2]) : null;
          if (year == null || monthNumber == null || day == null ||
              date != '${month}_${parts[2]}' ||
              !OtEntryValidator.isValidDate(year, monthNumber, day) ||
              (dateEntry.value != true && dateEntry.value != false)) {
            continue;
          }
          cloudDateState[date] = dateEntry.value == true;
          if (dateEntry.value == true) cloudDates.add(date);
        }
      }
    }

    final migrationComplete =
        migrationRead.exists && migrationRead.value == true;
    if (!migrationComplete) {
      // One-time legacy migration. Cloud false values are deletion tombstones
      // and must never be resurrected from a stale local list.
      for (final date in local) {
        final parts = date.split('_');
        final year = parts.length == 3 ? int.tryParse(parts[0]) : null;
        final month = parts.length == 3 ? int.tryParse(parts[1]) : null;
        final day = parts.length == 3 ? int.tryParse(parts[2]) : null;
        if (year == null || month == null || day == null ||
            !OtEntryValidator.isValidDate(year, month, day) ||
            cloudDateState.containsKey(date)) {
          continue;
        }
        final monthPath = '${parts[0]}_${parts[1]}';
        await DatabaseService.queueUserSetting(
          'users/$uid/settings/holidays/$monthPath/$date',
          value: true,
          onlyIfAbsent: true,
        );
        cloudDates.add(date);
      }
      await DatabaseService.queueUserSetting(
        'users/$uid/settings/holidayMigrationComplete',
        value: true,
        onlyIfAbsent: true,
      );
      final migrationSaved = await prefs.setBool(migrationLocalKey, true);
      if (!migrationSaved) {
        throw StateError('Could not save holiday migration state');
      }
    } else {
      await prefs.setBool(migrationLocalKey, true);
    }

    final localSaved = await prefs.setStringList(localKey, cloudDates.toList());
    if (!localSaved) throw StateError('Could not save holiday cache');
    return cloudDates;
  }

  static Future<void> toggleHoliday(int year, int month, int day) async {
    if (!OtEntryValidator.isValidDate(year, month, day)) {
      throw ArgumentError('Invalid holiday date');
    }
    final uid = account;
    final date = dateKey(year, month, day);
    // Persist false as a tombstone instead of deleting the cloud node. The
    // local cache and queue value are committed in one journaled transaction.
    await DatabaseService.queueUserSetting(
      _holidayCloudPath(uid, year, month, day),
      localMutation: (prefs) async {
        final key = 'ot_holidays_$uid';
        final values = (prefs.getStringList(key) ?? <String>[]).toSet();
        final remove = !values.add(date);
        if (remove) values.remove(date);
        final saved = await prefs.setStringList(key, values.toList());
        if (!saved) throw StateError('Could not save local holiday');
        return !remove;
      },
    );
  }
  static Future<bool> publishWidget(int year, int month, Map<int, double> data) async {
    final now = DateTime.now();
    if (year != now.year || month != now.month) return false;
    try {
      await _channel.invokeMethod<void>('updateWidget', {
        'month': '$year-${month.toString().padLeft(2, '0')}',
        'hours': data.values.fold<double>(0, (sum, v) => sum + v).toStringAsFixed(1),
        'days': data.values.where((v) => v > 0).length.toString(),
      });
      return true;
    } on PlatformException { return false; }
      on MissingPluginException { return false; }
  }
  static Future<void> clearWidget() async {
    try { await _channel.invokeMethod<void>('clearWidget'); }
    on PlatformException { /* Best effort. */ }
    on MissingPluginException { /* Non-Android platform. */ }
  }
  static Future<bool> saveFile(String name, String mime, String data) async =>
      await _channel.invokeMethod<bool>('saveFile', {'name': name, 'mime': mime, 'data': data}) ?? false;
  static Future<String?> pickBackup() => _channel.invokeMethod<String>('pickBackup');

  // Full online snapshot when the server is reachable; otherwise explicitly partial.
  // Apply durable local pending operations, including deletes, over that snapshot.
  /// Validates the cloud user node before marking a backup complete.
  /// A missing OT node is a valid empty diary; profile and OT must otherwise
  /// have the expected shape and all present records must be valid.
  static bool isCompleteCloudSnapshot(Object? raw) {
    if (raw is! Map) return false;
    final profile = raw['profile'];
    if (profile is! Map) return false;
    final name = profile['name']?.toString().trim() ?? '';
    final email = profile['email']?.toString().trim() ?? '';
    if (name.isEmpty || email.isEmpty || !email.contains('@')) return false;
    for (final field in ['basic', 'allowance', 'rate']) {
      final value = double.tryParse('${profile[field]}');
      if (value == null || !value.isFinite || value < 0) return false;
    }

    final ot = raw['ot'];
    if (ot != null) {
      if (ot is! Map) return false;
      for (final entry in ot.entries) {
        final month = '${entry.key}';
        if (!validMonth(month) || (entry.value is! Map && entry.value is! List)) {
          return false;
        }
        final decoded = decodeDays(entry.value, month);
        final sourceCount = entry.value is Map
            ? (entry.value as Map).length
            : (entry.value as List).where((value) => value != null).length;
        if (decoded.length != sourceCount) return false;
      }
    }

    final settings = raw['settings'];
    if (settings != null) {
      if (settings is! Map) return false;
      final monthlyTargets = settings['monthlyTargets'];
      if (monthlyTargets != null) {
        if (monthlyTargets is! Map) return false;
        for (final entry in monthlyTargets.entries) {
          final month = '${entry.key}';
          final hours = double.tryParse('${entry.value}');
          if (!validMonth(month) || hours == null ||
              !hours.isFinite || hours <= 0 || hours > 744) return false;
        }
      }
      final holidays = settings['holidays'];
      if (holidays != null) {
        if (holidays is! Map) return false;
        for (final monthEntry in holidays.entries) {
          final month = '${monthEntry.key}';
          if (!validMonth(month) || monthEntry.value is! Map) return false;
          for (final dateEntry in (monthEntry.value as Map).entries) {
            final date = '${dateEntry.key}';
            final parts = date.split('_');
            if (parts.length != 3 || dateEntry.value is! bool ||
                !OtEntryValidator.isValidDate(
                  int.tryParse(parts[0]) ?? 0,
                  int.tryParse(parts[1]) ?? 0,
                  int.tryParse(parts[2]) ?? 0,
                ) || !date.startsWith('${month}_')) return false;
          }
        }
      }
    }
    return true;
  }

  static Map<String, dynamic> _safeProfile(Map raw) {
    final profile = Map<String, dynamic>.from(raw);
    profile.removeWhere(
      (key, value) => RegExp(
        r'(password|token|secret|credential|auth)',
        caseSensitive: false,
      ).hasMatch(key),
    );
    return profile;
  }

  // Full online snapshot when cloud structure is valid; otherwise explicitly
  // partial. Local cache and durable pending operations are included as data.
  static Future<Map<String, dynamic>> snapshot() async {
    final uid = account;
    // Capture local caches and the durable queue before network I/O. If sync
    // completes while the cloud snapshot is loading, this captured queue still
    // preserves every local operation that existed at the snapshot boundary.
    final localState = await DatabaseService.localBackupState(userId: uid);
    if (account != uid) throw StateError('Account changed');
    final localPreferences = Map<String, Object?>.from(
      localState['preferences'] as Map,
    );
    final decodedQueue = Map<String, dynamic>.from(
      localState['pendingQueue'] as Map,
    );
    final localOt = <String, Map<String, double>>{};
    Object? cloudOt;
    final cloudTargets = <String, double>{};
    final cloudHolidays = <String>{};
    final cloudHolidayTombstones = <String>{};
    Map<String, dynamic>? profile;
    var cloudComplete = false;
    String reason = 'ক্লাউড ডেটা পাওয়া যায়নি; লোকাল ডেটা থেকে আংশিক ব্যাকআপ তৈরি হয়েছে।';

    if (DatabaseService.isOnline) {
      try {
        final value = await FirebaseDatabase.instance
            .ref('users/$uid')
            .get()
            .timeout(const Duration(seconds: 8));
        final raw = value.value;
        if (account != uid) throw StateError('Account changed');
        if (raw is Map) {
          final cloudProfile = raw['profile'];
          if (cloudProfile is Map) {
            profile = _safeProfile(cloudProfile);
          }
          cloudOt = raw['ot'];
          final settings = raw['settings'];
          if (settings is Map) {
            final monthlyTargets = settings['monthlyTargets'];
            if (monthlyTargets is Map) {
              for (final entry in monthlyTargets.entries) {
                final month = '${entry.key}';
                final hours = double.tryParse('${entry.value}');
                if (validMonth(month) && hours != null && hours.isFinite &&
                    hours > 0 && hours <= 744) cloudTargets[month] = hours;
              }
            }
            final holidayMonths = settings['holidays'];
            if (holidayMonths is Map) {
              for (final monthEntry in holidayMonths.entries) {
                final month = '${monthEntry.key}';
                if (!validMonth(month) || monthEntry.value is! Map) continue;
                for (final dateEntry in (monthEntry.value as Map).entries) {
                  final date = '${dateEntry.key}';
                  final parts = date.split('_');
                  if ((dateEntry.value == true || dateEntry.value == false) &&
                      parts.length == 3 &&
                      date.startsWith('${month}_') &&
                      OtEntryValidator.isValidDate(
                        int.tryParse(parts[0]) ?? 0,
                        int.tryParse(parts[1]) ?? 0,
                        int.tryParse(parts[2]) ?? 0,
                      )) {
                    if (dateEntry.value == true) {
                      cloudHolidays.add(date);
                    } else {
                      cloudHolidayTombstones.add(date);
                    }
                  }
                }
              }
            }
          }
          cloudComplete = isCompleteCloudSnapshot(raw);
        }
        reason = cloudComplete
            ? 'ক্লাউড Profile ও OT কাঠামো যাচাই হয়েছে।'
            : 'ক্লাউডে Profile/OT কাঠামো অসম্পূর্ণ বা অবৈধ; লোকাল ডেটা যুক্ত করা হয়েছে।';
      } catch (error) {
        if (account != uid) rethrow;
        reason = 'ক্লাউড পড়তে সমস্যা হয়েছে; লোকাল ডেটা যুক্ত করা হয়েছে।';
      }
    }

    if (account != uid) throw StateError('Account changed');
    // Keep validated local month caches separate; the merger applies cloud precedence.
    final prefix = 'ot_${uid}_';
    for (final entry in localPreferences.entries.where(
      (entry) => entry.key.startsWith(prefix),
    )) {
      final month = entry.key.substring(prefix.length);
      if (!validMonth(month) || entry.value is! String) continue;
      final decoded = decodeDays(jsonDecode(entry.value as String), month);
      localOt[month] = decoded;
    }
    if (profile == null) {
      final cached = localPreferences['profile_$uid'] as String?;
      if (cached != null) {
        profile = _safeProfile(jsonDecode(cached) as Map);
      }
    }

    // Preserve the exact durable queue in the backup, without credentials.
    // Merge its settings using the same cloud-wins / setIfAbsent semantics as
    // restore. This prevents stale local values from overriding cloud data.
    final pendingOperations = <Map<String, dynamic>>[];
    final mergerQueue = <String, dynamic>{};
    for (final entry in decodedQueue.entries) {
      final path = '${entry.key}';
      if (!path.startsWith('users/$uid/')) {
        throw const FormatException('Pending queue contains a foreign account path.');
      }
      if (entry.value is! Map) {
        throw const FormatException('Pending queue operation malformed.');
      }
      final item = Map<String, dynamic>.from(entry.value as Map);
      final operation = item['operation'];
      if (!['set', 'setIfAbsent', 'update', 'remove'].contains(operation)) {
        throw const FormatException('Pending queue operation is unknown.');
      }

      final safeItem = Map<String, dynamic>.from(item);
      if (path == 'users/$uid/profile' &&
          operation == 'update' &&
          item['value'] is Map) {
        safeItem['value'] = _safeProfile(item['value'] as Map);
      }
      mergerQueue[path] = safeItem;

      pendingOperations.add(<String, dynamic>{
        'path': path,
        'operation': operation,
        if (operation != 'remove')
          'value': path == 'users/$uid/profile' && item['value'] is Map
              ? _safeProfile(item['value'] as Map)
              : item['value'],
      });
    }

    final mergedSettings = BackupSettingsMerger.merge(
      userId: uid,
      profile: profile,
      cloudTargets: cloudTargets,
      cloudHolidays: cloudHolidays,
      cloudHolidayTombstones: cloudHolidayTombstones,
      pendingQueue: mergerQueue,
    );
    profile = mergedSettings.profile;

    final ot = OtBackupMerger.merge(
      cloudOt: cloudOt,
      localOt: localOt,
      pendingQueue: decodedQueue,
      userId: uid,
    );

    final targets = Map<String, double>.from(mergedSettings.targets);
    final targetPrefix = 'ot_target_${uid}_';
    for (final entry in localPreferences.entries.where(
      (entry) => entry.key.startsWith(targetPrefix),
    )) {
      final month = entry.key.substring(targetPrefix.length);
      final value = entry.value is double ? entry.value as double : null;
      if (validMonth(month) &&
          !mergedSettings.removedTargets.contains(month) &&
          value != null && value.isFinite && value > 0 && value <= 744) {
        targets.putIfAbsent(month, () => value);
      }
    }
    final cachedHolidays = localPreferences['ot_holidays_$uid'];
    final holidaysSet = Set<String>.from(mergedSettings.holidays)
      ..addAll(cachedHolidays is List
          ? cachedHolidays.whereType<String>()
          : <String>[])
      ..removeAll(mergedSettings.holidayTombstones);
    final holidays = holidaysSet.toList();
    final pendingPhoto =
        localPreferences['ot_pending_profile_photo_$uid'] as String?;
    final hasPendingPhoto = pendingPhoto != null && pendingPhoto.isNotEmpty;
    final complete = cloudComplete && !hasPendingPhoto;
    if (hasPendingPhoto) {
      reason = 'Profile Photo Upload Pending; ছবির মূল ফাইল JSON-এ নেই, তাই ব্যাকআপ আংশিক।';
    } else if (!complete && reason.isEmpty) {
      reason = 'সব প্রয়োজনীয় Cloud Data যাচাই করা যায়নি।';
    }

    final backup = <String, dynamic>{
      'format': 'ot-diary-backup-v1',
      'uid': uid,
      'complete': complete,
      'status': complete ? 'COMPLETE' : 'PARTIAL',
      'reason': complete ? 'ক্লাউড ডেটা ও pending operations যাচাই/একত্র করা হয়েছে।' : reason,
      'createdAt': DateTime.now().toIso8601String(),
      'profile': profile,
      'ot': ot,
      'targets': targets,
      'holidays': holidays,
      'pendingOperations': pendingOperations,
      'pendingPhotoUpload': hasPendingPhoto,
    };

    // Export must pass the exact same validator used by Restore. In particular,
    // do not label a cloud snapshot COMPLETE when a queued operation has a
    // supported UID prefix but an invalid path/value combination. Preserve the
    // durable queue and fail the export rather than silently dropping an item.
    validatedBackup(backup, uid);
    return backup;
  }
  static Map<String, Map<String, double>> validatedBackup(
    Map<String, dynamic> backup,
    String uid,
  ) {
    if (backup['format'] != 'ot-diary-backup-v1' ||
        backup['uid'] != uid ||
        backup['ot'] is! Map) {
      throw const FormatException('Invalid backup or different account');
    }

    final profile = backup['profile'];
    if (profile != null) {
      if (profile is! Map) throw const FormatException('Invalid profile backup');
      final sensitive = RegExp(r'(password|token|secret|credential|auth)', caseSensitive: false);
      for (final key in profile.keys) {
        if (sensitive.hasMatch('$key')) {
          throw const FormatException('Backup profile contains a sensitive credential field');
        }
      }
      for (final field in ['basic', 'allowance', 'rate']) {
        if (profile.containsKey(field)) {
          final value = double.tryParse('${profile[field]}');
          if (value == null || !value.isFinite || value < 0) {
            throw FormatException('Invalid profile numeric field: $field');
          }
        }
      }
    }

    final result = <String, Map<String, double>>{};
    final months = backup['ot'] as Map;
    if (months.length > 2412) throw const FormatException('Too many months');
    for (final entry in months.entries) {
      if (entry.key is! String ||
          !validMonth(entry.key as String) ||
          entry.value is! Map) {
        throw const FormatException('Invalid month');
      }
      final days = entry.value as Map;
      final valid = decodeDays(days, entry.key as String);
      if (valid.length != days.length) {
        throw const FormatException('Invalid day or hours');
      }
      result[entry.key as String] = valid;
    }

    final targets = backup['targets'];
    if (targets != null) {
      if (targets is! Map || targets.length > 2412) {
        throw const FormatException('Invalid monthly targets');
      }
      for (final entry in targets.entries) {
        final month = '${entry.key}';
        final hours = double.tryParse('${entry.value}');
        if (!validMonth(month) ||
            hours == null ||
            !hours.isFinite ||
            hours <= 0 ||
            hours > 744) {
          throw const FormatException('Invalid monthly target');
        }
      }
    }

    final holidays = backup['holidays'];
    if (holidays != null) {
      if (holidays is! List || holidays.length > 20000) {
        throw const FormatException('Invalid holiday list');
      }
      for (final rawDate in holidays) {
        if (rawDate is! String || !validHolidayDate(rawDate)) {
          throw const FormatException('Invalid holiday date');
        }
      }
    }

    final pending = backup['pendingOperations'];
    if (pending != null) {
      if (pending is! List || pending.length > 10000) {
        throw const FormatException('Invalid pending operation list');
      }
      for (final rawOperation in pending) {
        if (rawOperation is! Map) {
          throw const FormatException('Invalid pending operation');
        }
        final path = rawOperation['path']?.toString() ?? '';
        final operation = rawOperation['operation'];
        final value = rawOperation['value'];
        if (!path.startsWith('users/$uid/') ||
            !['set', 'setIfAbsent', 'update', 'remove'].contains(operation)) {
          throw const FormatException('Pending operation UID/path mismatch');
        }

        if (path == 'users/$uid/profile') {
          if (operation != 'update' || value is! Map) {
            throw const FormatException('Invalid pending profile operation');
          }
          for (final key in value.keys) {
            if (RegExp(r'(password|token|secret|credential|auth)', caseSensitive: false).hasMatch('$key')) {
              throw const FormatException('Pending profile contains a sensitive field');
            }
          }
          continue;
        }

        final profileFieldPrefix = 'users/$uid/profile/';
        if (path.startsWith(profileFieldPrefix)) {
          final field = path.substring(profileFieldPrefix.length);
          if (!['name', 'idNo', 'basic', 'allowance', 'rate', 'email'].contains(field) ||
              !['set', 'setIfAbsent', 'remove'].contains(operation)) {
            throw const FormatException('Invalid pending profile field operation');
          }
          if (operation != 'remove') {
            if (['name', 'idNo', 'email'].contains(field)) {
              final text = value?.toString().trim() ?? '';
              if (text.isEmpty || text.length > (field == 'email' ? 254 : 100)) {
                throw const FormatException('Invalid pending profile text field');
              }
            } else {
              final number = double.tryParse('$value');
              if (number == null || !number.isFinite || number < 0 ||
                  number > (field == 'rate' ? 1000000 : 100000000)) {
                throw const FormatException('Invalid pending profile numeric field');
              }
            }
          }
          continue;
        }

        final otPrefix = 'users/$uid/ot/';
        if (path.startsWith(otPrefix)) {
          final parts = path.substring(otPrefix.length).split('/');
          if (parts.isEmpty || !validMonth(parts[0])) {
            throw const FormatException('Invalid pending OT month');
          }
          if (parts.length == 1 && operation == 'remove') continue;
          final day = parts.length == 2 ? int.tryParse(parts[1]) : null;
          if (parts.length != 2 ||
              day == null ||
              !OtEntryValidator.isValidDate(
                int.parse(parts[0].split('_')[0]),
                int.parse(parts[0].split('_')[1]),
                day,
              ) ||
              !['set', 'setIfAbsent', 'remove'].contains(operation)) {
            throw const FormatException('Invalid pending OT operation');
          }
          if (operation != 'remove') {
            final hours = double.tryParse('$value');
            if (hours == null || !OtEntryValidator.isValidHours(hours) || hours <= 0) {
              throw const FormatException('Invalid pending OT hours');
            }
          }
          continue;
        }

        final targetPrefix = 'users/$uid/settings/monthlyTargets/';
        if (path.startsWith(targetPrefix)) {
          final month = path.substring(targetPrefix.length);
          if (!validMonth(month) ||
              !['set', 'setIfAbsent', 'remove'].contains(operation)) {
            throw const FormatException('Invalid pending target operation');
          }
          if (operation != 'remove') {
            final hours = double.tryParse('$value');
            if (hours == null || !hours.isFinite || hours <= 0 || hours > 744) {
              throw const FormatException('Invalid pending target value');
            }
          }
          continue;
        }

        final holidayPrefix = 'users/$uid/settings/holidays/';
        if (path.startsWith(holidayPrefix)) {
          final parts = path.substring(holidayPrefix.length).split('/');
          if (parts.length != 2 ||
              !validMonth(parts[0]) ||
              !['set', 'setIfAbsent', 'remove'].contains(operation)) {
            throw const FormatException('Invalid pending holiday operation');
          }
          final dateParts = parts[1].split('_');
          if (dateParts.length != 3 ||
              !parts[1].startsWith('${parts[0]}_') ||
              !OtEntryValidator.isValidDate(
                int.tryParse(dateParts[0]) ?? 0,
                int.tryParse(dateParts[1]) ?? 0,
                int.tryParse(dateParts[2]) ?? 0,
              )) {
            throw const FormatException('Invalid pending holiday date');
          }
          if (operation != 'remove' && value is! bool) {
            throw const FormatException('Invalid pending holiday value');
          }
          continue;
        }

        if (path == 'users/$uid/settings/holidayMigrationComplete' &&
            ['set', 'setIfAbsent'].contains(operation) &&
            value is bool) {
          continue;
        }
        throw const FormatException('Pending operation path is not supported');
      }
    }
    return result;
  }
  // Non-destructive restore fills absent OT and selected profile/settings fields.
  // Existing values and tombstones are preserved; avatar bytes are not restored.
  static Future<RestoreSummary> restoreMissing(
    Map<String, dynamic> backup, {
    bool restoreOt = true,
    bool restoreTargets = true,
    bool restoreHolidays = true,
    bool restoreProfile = true,
  }) async {
    final uid = account;
    final data = validatedBackup(backup, uid);
    if (await DatabaseService.hasPendingChanges()) {
      throw StateError('Existing pending changes must be resolved before restore');
    }

    var restoredOt = 0;
    var restoredTargets = 0;
    var restoredHolidays = 0;
    var restoredProfileFields = 0;
    var alreadyPresent = 0;
    var queuedForSync = 0;
    var skipped = 0;

    if (restoreOt) {
      for (final month in data.entries) {
        for (final day in month.value.entries) {
          if (account != uid) {
            throw StateError('Account changed; restore stopped safely');
          }
          if (DatabaseService.isOnline) {
            try {
              final result = await FirebaseDatabase.instance
                  .ref('users/' + uid + '/ot/' + month.key + '/' + day.key)
                  .runTransaction((current) {
                if (current != null) return Transaction.abort();
                return Transaction.success(day.value);
              }, applyLocally: false);
              if (result.committed) {
                restoredOt++;
              } else {
                alreadyPresent++;
              }
              continue;
            } catch (_) {
              if (DatabaseService.isOnline) rethrow;
            }
          }

          final parts = month.key.split('_');
          final outcome = await DatabaseService.queueRestoreMissingOTDay(
            int.parse(parts[0]),
            int.parse(parts[1]),
            int.parse(day.key),
            day.value,
          );
          if (outcome.restored) restoredOt++;
          if (outcome.alreadyPresent) alreadyPresent++;
          if (outcome.queued) queuedForSync++;
          if (outcome.skipped) skipped++;
        }

        // Refresh the complete month cache after online set-if-absent checks.
        // This adopts authoritative cloud values for days that already existed.
        if (DatabaseService.isOnline && account == uid) {
          final parts = month.key.split('_');
          await DatabaseService.getMonthData(
            int.parse(parts[0]),
            int.parse(parts[1]),
          );
        }
      }
    }

    final prefs = await SharedPreferences.getInstance();
    if (account != uid) throw StateError('Account changed');
    final targets = backup['targets'];
    if (restoreTargets && targets is Map) {
      for (final entry in targets.entries) {
        final month = entry.key.toString();
        final hours = double.tryParse(entry.value.toString());
        if (!validMonth(month) ||
            hours == null ||
            !hours.isFinite ||
            hours <= 0 ||
            hours > 744) {
          skipped++;
          continue;
        }
        final parts = month.split('_');
        final year = int.parse(parts[0]);
        final monthNumber = int.parse(parts[1]);
        final key = 'ot_target_' + uid + '_' + month;
        final localValue = prefs.getDouble(key);
        final safeLocal = prefs.containsKey(key) &&
            localValue != null &&
            localValue.isFinite &&
            localValue > 0 &&
            localValue <= 744;
        if (!DatabaseService.isOnline) {
          var hadLocalValue = false;
          final queued = await DatabaseService.queueUserSetting(
            _targetCloudPath(uid, year, monthNumber),
            onlyIfAbsent: true,
            localMutation: (lockedPrefs) async {
              final cached = lockedPrefs.getDouble(key);
              hadLocalValue = lockedPrefs.containsKey(key) &&
                  cached != null &&
                  cached.isFinite &&
                  cached > 0 &&
                  cached <= 744;
              if (hadLocalValue) return cached;
              final saved = await lockedPrefs.setDouble(key, hours);
              if (!saved) {
                throw StateError('Could not persist restored target ' + month);
              }
              return hours;
            },
          );
          if (!queued) {
            skipped++;
            continue;
          }
          if (hadLocalValue) {
            alreadyPresent++;
          } else {
            restoredTargets++;
          }
          queuedForSync++;
          continue;
        }

        final cloud = await DatabaseService.readCloudSettingResult(
          _targetCloudPath(uid, year, monthNumber),
        );
        if (!cloud.readable) {
          if (!DatabaseService.isOnline) {
            var hadLocalValue = false;
            final queued = await DatabaseService.queueUserSetting(
              _targetCloudPath(uid, year, monthNumber),
              onlyIfAbsent: true,
              localMutation: (lockedPrefs) async {
                final cached = lockedPrefs.getDouble(key);
                hadLocalValue = lockedPrefs.containsKey(key) &&
                    cached != null &&
                    cached.isFinite &&
                    cached > 0 &&
                    cached <= 744;
                if (hadLocalValue) return cached;
                final saved = await lockedPrefs.setDouble(key, hours);
                if (!saved) {
                  throw StateError('Could not persist restored target ' + month);
                }
                return hours;
              },
            );
            if (!queued) {
              skipped++;
              continue;
            }
            if (hadLocalValue) {
              alreadyPresent++;
            } else {
              restoredTargets++;
            }
            queuedForSync++;
            continue;
          }
          throw StateError('Cannot verify existing cloud target for ' + month);
        }

        if (cloud.exists) {
          final cloudValue = double.tryParse(cloud.value.toString());
          if (cloudValue != null &&
              cloudValue.isFinite &&
              cloudValue > 0 &&
              cloudValue <= 744) {
            if (!safeLocal || localValue != cloudValue) {
              await DatabaseService.updateLocalUserData<void>(
                (lockedPrefs) async {
                  final saved = await lockedPrefs.setDouble(key, cloudValue);
                  if (!saved) {
                    throw StateError('Could not reconcile cloud target ' + month);
                  }
                },
                userId: uid,
              );
              restoredTargets++;
            } else {
              alreadyPresent++;
            }
          } else {
            skipped++;
          }
          continue;
        }

        var hadLocalValue = false;
        final queued = await DatabaseService.queueUserSetting(
          _targetCloudPath(uid, year, monthNumber),
          onlyIfAbsent: true,
          localMutation: (lockedPrefs) async {
            final cached = lockedPrefs.getDouble(key);
            hadLocalValue = lockedPrefs.containsKey(key) &&
                cached != null &&
                cached.isFinite &&
                cached > 0 &&
                cached <= 744;
            if (hadLocalValue) return cached;
            final saved = await lockedPrefs.setDouble(key, hours);
            if (!saved) {
              throw StateError('Could not persist restored target ' + month);
            }
            return hours;
          },
        );
        if (!queued) {
          skipped++;
          continue;
        }
        if (hadLocalValue) {
          alreadyPresent++;
        } else {
          restoredTargets++;
        }
        queuedForSync++;
      }
    }

    final rawHolidays = backup['holidays'];
    if (restoreHolidays && rawHolidays is List) {
      final localKey = 'ot_holidays_' + uid;
      final validDates = uniqueValidHolidayDates(rawHolidays);
      skipped += rawHolidays.length - validDates.length;

      for (final item in validDates) {
        final parts = item.split('_');
        final path = 'users/' + uid + '/settings/holidays/' +
            parts[0] + '_' + parts[1] + '/' + item;

        if (!DatabaseService.isOnline) {
          var addedLocally = false;
          final queued = await DatabaseService.queueUserSetting(
            path,
            onlyIfAbsent: true,
            localMutation: (lockedPrefs) async {
              final current =
                  (lockedPrefs.getStringList(localKey) ?? <String>[]).toSet();
              addedLocally = current.add(item);
              final saved = await lockedPrefs.setStringList(
                localKey,
                current.toList(),
              );
              if (!saved) {
                throw StateError('Could not persist restored holiday ' + item);
              }
              return true;
            },
          );
          if (!queued) {
            skipped++;
            continue;
          }
          if (addedLocally) {
            restoredHolidays++;
          } else {
            alreadyPresent++;
          }
          queuedForSync++;
          continue;
        }

        final cloud = await DatabaseService.readCloudSettingResult(path);
        if (!cloud.readable) {
          if (!DatabaseService.isOnline) {
            var addedLocally = false;
            final queued = await DatabaseService.queueUserSetting(
              path,
              onlyIfAbsent: true,
              localMutation: (lockedPrefs) async {
                final current =
                    (lockedPrefs.getStringList(localKey) ?? <String>[]).toSet();
                addedLocally = current.add(item);
                final saved = await lockedPrefs.setStringList(
                  localKey,
                  current.toList(),
                );
                if (!saved) {
                  throw StateError('Could not persist restored holiday ' + item);
                }
                return true;
              },
            );
            if (!queued) {
              skipped++;
              continue;
            }
            if (addedLocally) {
              restoredHolidays++;
            } else {
              alreadyPresent++;
            }
            queuedForSync++;
            continue;
          }
          throw StateError('Cannot verify existing cloud holiday ' + item);
        }

        if (cloud.exists) {
          final added = await DatabaseService.updateLocalUserData<bool>(
            (lockedPrefs) async {
              final current =
                  (lockedPrefs.getStringList(localKey) ?? <String>[]).toSet();
              final didAdd = HolidayRestoreReconciler.applyCloudValue(
                current,
                item,
                cloudExists: true,
                cloudValue: cloud.value,
              );
              final saved = await lockedPrefs.setStringList(
                localKey,
                current.toList(),
              );
              if (!saved) {
                throw StateError('Could not reconcile restored holiday ' + item);
              }
              return didAdd;
            },
            userId: uid,
          );
          if (added) {
            restoredHolidays++;
          } else if (cloud.value == true) {
            alreadyPresent++;
          } else {
            // A cloud deletion tombstone takes precedence over an old backup.
            skipped++;
          }
          continue;
        }

        var addedLocally = false;
        final queued = await DatabaseService.queueUserSetting(
          path,
          onlyIfAbsent: true,
          localMutation: (lockedPrefs) async {
            final current =
                (lockedPrefs.getStringList(localKey) ?? <String>[]).toSet();
            addedLocally = current.add(item);
            final saved = await lockedPrefs.setStringList(
              localKey,
              current.toList(),
            );
            if (!saved) {
              throw StateError('Could not persist restored holiday ' + item);
            }
            return true;
          },
        );
        if (!queued) {
          skipped++;
          continue;
        }
        if (addedLocally) {
          restoredHolidays++;
        } else {
          alreadyPresent++;
        }
        queuedForSync++;
      }
    }

    if (restoreProfile) {
      final profile = backup['profile'];
      if (profile is Map) {
        for (final field in ['name', 'idNo', 'basic', 'allowance', 'rate', 'email']) {
          if (!profile.containsKey(field)) continue;
          final rawValue = profile[field];
          Object? safeValue;
          if (['name', 'idNo', 'email'].contains(field)) {
            final value = rawValue?.toString().trim() ?? '';
            if (value.isEmpty ||
                value.length > (field == 'email' ? 254 : 100) ||
                (field == 'email' && !value.contains('@'))) {
              skipped++;
              continue;
            }
            safeValue = value;
          } else {
            final max = field == 'rate'
                ? ProfileInputValidator.maxOtRate
                : field == 'basic'
                    ? ProfileInputValidator.maxBasicSalary
                    : ProfileInputValidator.maxAllowance;
            final value = ProfileInputValidator.parseNonNegativeFinite(
              rawValue.toString(),
              max: max,
            );
            if (value == null) {
              skipped++;
              continue;
            }
            safeValue = value;
          }

          final outcome = await DatabaseService.queueRestoreProfileField(
            field,
            safeValue,
          );
          if (outcome.restored) restoredProfileFields++;
          if (outcome.alreadyPresent) alreadyPresent++;
          if (outcome.queued) queuedForSync++;
          if (outcome.skipped) skipped++;
        }
      }
    }

    if (account != uid) throw StateError('Account changed');
    return RestoreSummary(
      otRecords: restoredOt,
      targets: restoredTargets,
      holidays: restoredHolidays,
      profileFields: restoredProfileFields,
      alreadyPresent: alreadyPresent,
      queuedForSync: queuedForSync,
      skipped: skipped,
      pendingSync: await DatabaseService.hasPendingChanges(),
    );
  }
  static String csv(int year, int month, Map<int, double> data, double rate) {
    final b = StringBuffer('\uFEFFDate,OT Hours,Estimated OT BDT\r\n');
    final key = monthKey(year, month).replaceAll('_', '-');
    final days = DateTime(year, month + 1, 0).day;
    for (var d = 1; d <= days; d++) {
      final h = data[d] ?? 0;
      b.write('$key-${d.toString().padLeft(2, '0')},${h.toStringAsFixed(2)},${(h * rate).toStringAsFixed(2)}\r\n');
    }
    return b.toString();
  }
  // Flutter's text engine shapes Bengali text. Render each page into PNG before
  // embedding in PDF (offline, no remote fonts; text is not searchable).
  static Future<void> bengaliPdf(int year, int month, Map<int, double> data, UserProfile profile) async {
    final doc = pw.Document();
    final total = data.values.fold<double>(0, (s, h) => s + h);
    final days = DateTime(year, month + 1, 0).day;
    const width = 1190;
    const height = 1684;
    for (var start = 1; start <= days; start += 16) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(const Rect.fromLTWH(0, 0, 1190, 1684), Paint()..color = Colors.white);
      void text(String value, double x, double y, double size, {bool bold = false, double maxWidth = 1060, Color color = const Color(0xFF142C36)}) {
        final painter = TextPainter(text: TextSpan(text: value, style: TextStyle(fontFamily: 'HindSiliguri', fontSize: size, fontWeight: bold ? FontWeight.w700 : FontWeight.w400, color: color)), textDirection: TextDirection.ltr, maxLines: 2, ellipsis: '…');
        painter.layout(maxWidth: maxWidth);
        painter.paint(canvas, Offset(x, y));
        painter.dispose();
      }
      canvas.drawRect(const Rect.fromLTWH(0, 0, 1190, 200), Paint()..color = const Color(0xFF103E43));
      text('OT DIARY  |  মাসিক ওভারটাইম রিপোর্ট', 64, 48, 44, bold: true, color: Colors.white);
      text('$year-${month.toString().padLeft(2, '0')}', 64, 115, 32, color: Colors.white);
      text('নাম: ${profile.name}   |   আইডি: ${profile.idNo}', 64, 225, 32, bold: true);
      text('মোট OT: ${total.toStringAsFixed(2)} ঘণ্টা   |   দিন: ${data.length}', 64, 315, 32);
      text('আনুমানিক OT আয়: ৳${(total * profile.rate).toStringAsFixed(2)}', 64, 370, 32);
      text('মোট বেতন: ৳${(profile.basic + profile.allowance + total * profile.rate).toStringAsFixed(2)}', 64, 425, 32);
      canvas.drawRect(const Rect.fromLTWH(64, 510, 1062, 58), Paint()..color = const Color(0xFFE0F3EE));
      text('তারিখ', 90, 518, 30, bold: true); text('OT ঘণ্টা', 450, 518, 30, bold: true); text('OT আয় (৳)', 800, 518, 30, bold: true);
      for (var d = start; d <= days && d < start + 16; d++) {
        final y = 572.0 + (d - start) * 59;
        if (d.isEven) canvas.drawRect(Rect.fromLTWH(64, y, 1062, 59), Paint()..color = const Color(0xFFF4F7F8));
        final h = data[d] ?? 0;
        text('$d', 90, y + 8, 29); text(h.toStringAsFixed(2), 450, y + 8, 29); text((h * profile.rate).toStringAsFixed(2), 800, y + 8, 29);
      }
      text('বর্তমান OT রেট অনুযায়ী আনুমানিক হিসাব  |  পৃষ্ঠা ${(start - 1) ~/ 16 + 1}', 64, 1570, 25);
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, height);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose(); picture.dispose();
      if (bytes == null) throw StateError('Unable to render PDF');
      final page = pw.MemoryImage(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
      doc.addPage(pw.Page(pageFormat: PdfPageFormat.a4, margin: pw.EdgeInsets.zero, build: (_) => pw.Center(child: pw.Image(page, fit: pw.BoxFit.contain))));
    }
    await Printing.sharePdf(bytes: await doc.save(), filename: 'OT_BN_${monthKey(year, month)}.pdf');
  }
}
