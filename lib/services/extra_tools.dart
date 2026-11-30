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
import 'database_service.dart';

class RestoreSummary {
  const RestoreSummary({
    required this.otRecords,
    required this.targets,
    required this.holidays,
    required this.profileFields,
    required this.pendingSync,
  });

  final int otRecords;
  final int targets;
  final int holidays;
  final int profileFields;
  final bool pendingSync;
}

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
    if (!RegExp(r'^(19|20|21)[0-9]{2}_(0[1-9]|1[0-2])_(0[1-9]|[12][0-9]|3[01])
    final p = key.split('_');
    return DateTime(int.parse(p[0]), int.parse(p[1]) + 1, 0).day;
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

  static Future<double> target(int year, int month) async {
    if (year < 1900 || year > 2100 || month < 1 || month > 12) {
      throw ArgumentError('Invalid target month');
    }
    final uid = account;
    final prefs = await SharedPreferences.getInstance();
    final key = 'ot_target_${uid}_${monthKey(year, month)}';
    final cloud = await DatabaseService.readCloudSetting(_targetCloudPath(uid, year, month));
    final cloudValue = double.tryParse('$cloud');
    if (cloudValue != null && cloudValue.isFinite && cloudValue > 0 && cloudValue <= 744) {
      await prefs.setDouble(key, cloudValue);
      return cloudValue;
    }
    if (prefs.containsKey(key)) {
      final local = prefs.getDouble(key);
      if (local != null && local.isFinite && local > 0 && local <= 744) {
        await DatabaseService.queueUserSetting(
          _targetCloudPath(uid, year, month),
          value: local,
          onlyIfAbsent: true,
        );
        return local;
      }
    }
    return 120;
  }

  static Future<void> setTarget(int year, int month, double hours) async {
    if (year < 1900 || year > 2100 || month < 1 || month > 12 ||
        !hours.isFinite || hours <= 0 || hours > 744) {
      throw ArgumentError('Invalid target');
    }
    final uid = account;
    final prefs = await SharedPreferences.getInstance();
    final key = 'ot_target_${uid}_${monthKey(year, month)}';
    final hadValue = prefs.containsKey(key);
    final oldValue = prefs.getDouble(key);
    final saved = await prefs.setDouble(key, hours);
    if (!saved) throw StateError('Could not save local monthly target');
    try {
      await DatabaseService.queueUserSetting(
        _targetCloudPath(uid, year, month),
        value: hours,
      );
    } catch (_) {
      if (hadValue && oldValue != null) {
        await prefs.setDouble(key, oldValue);
      } else {
        await prefs.remove(key);
      }
      rethrow;
    }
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
    final prefs = await SharedPreferences.getInstance();
    final key = 'ot_holidays_$uid';
    final oldValues = (prefs.getStringList(key) ?? <String>[]).toSet();
    final values = Set<String>.from(oldValues);
    final date = dateKey(year, month, day);
    final remove = !values.add(date);
    if (remove) values.remove(date);
    final saved = await prefs.setStringList(key, values.toList());
    if (!saved) throw StateError('Could not save local holiday');
    try {
      // Persist false as a tombstone instead of deleting the cloud node.
      // This prevents stale devices from recreating a removed holiday.
      await DatabaseService.queueUserSetting(
        _holidayCloudPath(uid, year, month, day),
        value: !remove,
      );
    } catch (_) {
      await prefs.setStringList(key, oldValues.toList());
      rethrow;
    }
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
    final prefs = await SharedPreferences.getInstance();
    final ot = <String, Map<String, double>>{};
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
          final months = raw['ot'];
          if (months is Map) {
            for (final entry in months.entries) {
              final key = '${entry.key}';
              if (validMonth(key)) ot[key] = decodeDays(entry.value, key);
            }
          }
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
    // Add local months missing from cloud; cloud values remain the base.
    final prefix = 'ot_${uid}_';
    for (final key in prefs.getKeys().where((key) => key.startsWith(prefix))) {
      final month = key.substring(prefix.length);
      if (!validMonth(month)) continue;
      final raw = prefs.getString(key);
      if (raw == null) continue;
      final decoded = decodeDays(jsonDecode(raw), month);
      final combined = ot.putIfAbsent(month, () => <String, double>{});
      for (final entry in decoded.entries) {
        combined.putIfAbsent(entry.key, () => entry.value);
      }
    }
    if (profile == null) {
      final cached = prefs.getString('profile_$uid');
      if (cached != null) {
        profile = _safeProfile(jsonDecode(cached) as Map);
      }
    }

    // Preserve the exact durable queue in the backup, without credentials.
    // Its operations are also applied to the consolidated OT/profile data.
    final pendingOperations = <Map<String, dynamic>>[];
    final rawQueue = prefs.getString('ot_pending_sync_$uid');
    if (rawQueue != null && rawQueue.isNotEmpty) {
      final decodedQueue = jsonDecode(rawQueue);
      if (decodedQueue is! Map) {
        throw const FormatException('Pending queue malformed; original queue preserved.');
      }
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
        pendingOperations.add(<String, dynamic>{
          'path': path,
          'operation': operation,
          if (operation != 'remove')
            'value': path == 'users/$uid/profile' && item['value'] is Map
                ? _safeProfile(item['value'] as Map)
                : item['value'],
        });
        if (path == 'users/$uid/profile' &&
            operation == 'update' &&
            item['value'] is Map) {
          profile = <String, dynamic>{
            ...?profile,
            ..._safeProfile(item['value'] as Map),
          };
        }
        final profileFieldPrefix = 'users/$uid/profile/';
        if (path.startsWith(profileFieldPrefix)) {
          final field = path.substring(profileFieldPrefix.length);
          if (!['name', 'idNo', 'basic', 'allowance', 'rate', 'email'].contains(field)) {
            throw const FormatException('Pending profile field is not supported');
          }
          if (operation == 'remove') {
            profile?.remove(field);
          } else {
            profile = <String, dynamic>{
              ...?profile,
              field: item['value'],
            };
          }
          continue;
        }
        final targetPathPrefix = 'users/$uid/settings/monthlyTargets/';
        if (path.startsWith(targetPathPrefix)) {
          final month = path.substring(targetPathPrefix.length);
          if (!validMonth(month)) continue;
          if (operation == 'remove') {
            cloudTargets.remove(month);
          } else {
            final hours = double.tryParse('${item['value']}');
            if (hours == null || !hours.isFinite || hours <= 0 || hours > 744) {
              throw const FormatException('Pending target value is invalid.');
            }
            cloudTargets[month] = hours;
          }
          continue;
        }
        final holidayPathPrefix = 'users/$uid/settings/holidays/';
        if (path.startsWith(holidayPathPrefix)) {
          final parts = path.substring(holidayPathPrefix.length).split('/');
          if (parts.length != 2 || !validMonth(parts[0])) continue;
          final date = parts[1];
          final dateParts = date.split('_');
          if (dateParts.length != 3 ||
              !OtEntryValidator.isValidDate(
                int.tryParse(dateParts[0]) ?? 0,
                int.tryParse(dateParts[1]) ?? 0,
                int.tryParse(dateParts[2]) ?? 0,
              )) throw const FormatException('Pending holiday date is invalid.');
          if (operation == 'remove' || item['value'] == false) {
            cloudHolidays.remove(date);
            cloudHolidayTombstones.add(date);
          } else if (item['value'] == true) {
            cloudHolidays.add(date);
            cloudHolidayTombstones.remove(date);
          } else {
            throw const FormatException('Pending holiday value is invalid.');
          }
          continue;
        }
        final pathPrefix = 'users/$uid/ot/';
        if (!path.startsWith(pathPrefix)) continue;
        final parts = path.substring(pathPrefix.length).split('/');
        if (parts.isEmpty || !validMonth(parts.first)) continue;
        if (parts.length == 1 && operation == 'remove') {
          ot.remove(parts.first);
        } else if (parts.length == 2) {
          final month = ot.putIfAbsent(parts[0], () => <String, double>{});
          if (operation == 'remove') {
            month.remove(parts[1]);
          } else if (operation == 'set') {
            final decoded = decodeDays({parts[1]: item['value']}, parts[0]);
            if (decoded.isEmpty) {
              throw const FormatException('Pending OT value is invalid.');
            }
            month.addAll(decoded);
          }
        }
      }
    }

    final targets = Map<String, double>.from(cloudTargets);
    final targetPrefix = 'ot_target_${uid}_';
    for (final key in prefs.getKeys().where((key) => key.startsWith(targetPrefix))) {
      final month = key.substring(targetPrefix.length);
      final value = prefs.getDouble(key);
      if (validMonth(month) && value != null && value.isFinite && value > 0 && value <= 744) {
        targets.putIfAbsent(month, () => value);
      }
    }
    final holidaysSet = Set<String>.from(cloudHolidays)
      ..addAll(prefs.getStringList('ot_holidays_$uid') ?? <String>[])
      ..removeAll(cloudHolidayTombstones);
    final holidays = holidaysSet.toList();
    final pendingPhoto = prefs.getString('ot_pending_profile_photo_$uid');
    final hasPendingPhoto = pendingPhoto != null && pendingPhoto.isNotEmpty;
    final complete = cloudComplete && !hasPendingPhoto;
    if (hasPendingPhoto) {
      reason = 'Profile Photo Upload Pending; ছবির মূল ফাইল JSON-এ নেই, তাই ব্যাকআপ আংশিক।';
    } else if (!complete && reason.isEmpty) {
      reason = 'সব প্রয়োজনীয় Cloud Data যাচাই করা যায়নি।';
    }

    return <String, dynamic>{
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
              !['set', 'remove'].contains(operation)) {
            throw const FormatException('Invalid pending OT operation');
          }
          if (operation == 'set') {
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
  // Online-only, non-destructive restore: server transactions fill absent days.
  // Profile and avatar remain unchanged; profile metadata in backup is informational.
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
    var online = DatabaseService.isOnline;
    var restored = 0;
    if (restoreOt) {
      for (final month in data.entries) {
        for (final day in month.value.entries) {
        if (account != uid) throw StateError('Account changed; restore stopped safely');
        online = DatabaseService.isOnline;
        if (online) {
          try {
            final result = await FirebaseDatabase.instance
                .ref('users/$uid/ot/${month.key}/${day.key}')
                .runTransaction((current) {
              if (current != null) return Transaction.abort();
              return Transaction.success(day.value);
            }, applyLocally: false);
            if (result.committed) restored++;
          } catch (_) {
            if (DatabaseService.isOnline) rethrow;
            online = false;
          }
        }
          if (!online) {
            final parts = month.key.split('_');
            final queued = await DatabaseService.queueRestoreMissingOTDay(
              int.parse(parts[0]),
              int.parse(parts[1]),
              int.parse(day.key),
              day.value,
            );
            if (queued) restored++;
          }
        }
      }
    }
    final prefs = await SharedPreferences.getInstance();
    if (account != uid) throw StateError('Account changed');
    var restoredTargets = 0;
    final targets = backup['targets'];
    if (restoreTargets && targets is Map) {
      for (final entry in targets.entries) {
        final month = '${entry.key}';
        final hours = double.tryParse('${entry.value}');
        final key = 'ot_target_${uid}_$month';
        if (!validMonth(month) ||
            hours == null ||
            !hours.isFinite ||
            hours <= 0 ||
            hours > 744) {
          continue;
        }
        final parts = month.split('_');
        final year = int.parse(parts[0]);
        final monthNumber = int.parse(parts[1]);
        final localExists = prefs.containsKey(key);
        final localValue = prefs.getDouble(key);
        final safeLocal = localExists &&
            localValue != null &&
            localValue.isFinite &&
            localValue > 0 &&
            localValue <= 744;
        final valueToSync = safeLocal ? localValue : hours;
        if (!DatabaseService.isOnline) {
          await DatabaseService.queueUserSetting(
            _targetCloudPath(uid, year, monthNumber),
            value: valueToSync,
            onlyIfAbsent: true,
          );
          restoredTargets++;
          if (!safeLocal) {
            final saved = await prefs.setDouble(key, hours);
            if (!saved) throw StateError('Could not persist restored target $month');
          }
          continue;
        }
        final cloud = await DatabaseService.readCloudSettingResult(
          _targetCloudPath(uid, year, monthNumber),
        );
        if (!cloud.readable) {
          if (!DatabaseService.isOnline) {
            await DatabaseService.queueUserSetting(
              _targetCloudPath(uid, year, monthNumber),
              value: valueToSync,
              onlyIfAbsent: true,
            );
            restoredTargets++;
            if (!safeLocal) {
              final saved = await prefs.setDouble(key, hours);
              if (!saved) throw StateError('Could not persist restored target $month');
            }
            continue;
          }
          throw StateError('Cannot verify existing cloud target for $month');
        }
        if (cloud.exists) continue; // never overwrite an existing cloud target
        // Local may exist while Cloud is missing. Queue the current local
        // value rather than skipping it or replacing it with older backup data.
        await DatabaseService.queueUserSetting(
          _targetCloudPath(uid, year, monthNumber),
          value: valueToSync,
          onlyIfAbsent: true,
        );
        restoredTargets++;
        if (!safeLocal) {
          final saved = await prefs.setDouble(key, hours);
          if (!saved) throw StateError('Could not persist restored target $month');
        }
      }
    }

    var restoredHolidays = 0;
    final holidays = backup['holidays'];
    if (restoreHolidays && holidays is List) {
      final localKey = 'ot_holidays_$uid';
      final values = (prefs.getStringList(localKey) ?? <String>[]).toSet();
      for (final item in uniqueValidHolidayDates(holidays)) {
        if (!validHolidayDate(item)) continue;
        final parts = item.split('_');
        final path = 'users/$uid/settings/holidays/${parts[0]}_${parts[1]}/$item';
        if (!DatabaseService.isOnline) {
          await DatabaseService.queueUserSetting(
            path,
            value: true,
            onlyIfAbsent: true,
          );
          values.add(item);
          restoredHolidays++;
          continue;
        }
        final cloud = await DatabaseService.readCloudSettingResult(path);
        if (!cloud.readable) {
          if (!DatabaseService.isOnline) {
            await DatabaseService.queueUserSetting(
              path,
              value: true,
              onlyIfAbsent: true,
            );
            values.add(item);
            restoredHolidays++;
            continue;
          }
          throw StateError('Cannot verify existing cloud holiday $item');
        }
        if (cloud.exists) {
          // true means already present; false is a deletion tombstone and must
          // not be resurrected from an older backup.
          if (cloud.value == true && values.add(item)) restoredHolidays++;
          continue;
        }
        // Local may exist while Cloud is missing; add an idempotent cloud
        // operation and preserve the existing local set.
        await DatabaseService.queueUserSetting(
          path,
          value: true,
          onlyIfAbsent: true,
        );
        values.add(item);
        restoredHolidays++;
      }
      final saved = await prefs.setStringList(localKey, values.toList());
      if (!saved) throw StateError('Could not persist restored holiday cache');
    }
    var restoredProfileFields = 0;
    if (restoreProfile) {
      final profile = backup['profile'];
      if (profile is Map) {
        for (final field in ['name', 'idNo', 'basic', 'allowance', 'rate', 'email']) {
          if (!profile.containsKey(field)) continue;
          final rawValue = profile[field];
          Object? safeValue;
          if (['name', 'idNo', 'email'].contains(field)) {
            final value = rawValue?.toString().trim() ?? '';
            if (value.isEmpty || value.length > (field == 'email' ? 254 : 100) ||
                (field == 'email' && !value.contains('@'))) {
              continue;
            }
            safeValue = value;
          } else {
            final value = double.tryParse('$rawValue');
            final max = field == 'rate' ? 1000000.0 : 100000000.0;
            if (value == null || !value.isFinite || value < 0 || value > max) {
              continue;
            }
            safeValue = value;
          }
          if (safeValue != null &&
              await DatabaseService.queueRestoreProfileField(field, safeValue)) {
            restoredProfileFields++;
          }
        }
      }
    }
    if (account != uid) throw StateError('Account changed');
    final pending = await DatabaseService.hasPendingChanges();
    return RestoreSummary(
      otRecords: restored,
      targets: restoredTargets,
      holidays: restoredHolidays,
      profileFields: restoredProfileFields,
      pendingSync: pending,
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
).hasMatch(value)) {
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
    final p = key.split('_');
    return DateTime(int.parse(p[0]), int.parse(p[1]) + 1, 0).day;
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

  static Future<double> target(int year, int month) async {
    if (year < 1900 || year > 2100 || month < 1 || month > 12) {
      throw ArgumentError('Invalid target month');
    }
    final uid = account;
    final prefs = await SharedPreferences.getInstance();
    final key = 'ot_target_${uid}_${monthKey(year, month)}';
    final cloud = await DatabaseService.readCloudSetting(_targetCloudPath(uid, year, month));
    final cloudValue = double.tryParse('$cloud');
    if (cloudValue != null && cloudValue.isFinite && cloudValue > 0 && cloudValue <= 744) {
      await prefs.setDouble(key, cloudValue);
      return cloudValue;
    }
    if (prefs.containsKey(key)) {
      final local = prefs.getDouble(key);
      if (local != null && local.isFinite && local > 0 && local <= 744) {
        await DatabaseService.queueUserSetting(
          _targetCloudPath(uid, year, month),
          value: local,
          onlyIfAbsent: true,
        );
        return local;
      }
    }
    return 120;
  }

  static Future<void> setTarget(int year, int month, double hours) async {
    if (year < 1900 || year > 2100 || month < 1 || month > 12 ||
        !hours.isFinite || hours <= 0 || hours > 744) {
      throw ArgumentError('Invalid target');
    }
    final uid = account;
    final prefs = await SharedPreferences.getInstance();
    final key = 'ot_target_${uid}_${monthKey(year, month)}';
    final hadValue = prefs.containsKey(key);
    final oldValue = prefs.getDouble(key);
    final saved = await prefs.setDouble(key, hours);
    if (!saved) throw StateError('Could not save local monthly target');
    try {
      await DatabaseService.queueUserSetting(
        _targetCloudPath(uid, year, month),
        value: hours,
      );
    } catch (_) {
      if (hadValue && oldValue != null) {
        await prefs.setDouble(key, oldValue);
      } else {
        await prefs.remove(key);
      }
      rethrow;
    }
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
    final prefs = await SharedPreferences.getInstance();
    final key = 'ot_holidays_$uid';
    final oldValues = (prefs.getStringList(key) ?? <String>[]).toSet();
    final values = Set<String>.from(oldValues);
    final date = dateKey(year, month, day);
    final remove = !values.add(date);
    if (remove) values.remove(date);
    final saved = await prefs.setStringList(key, values.toList());
    if (!saved) throw StateError('Could not save local holiday');
    try {
      // Persist false as a tombstone instead of deleting the cloud node.
      // This prevents stale devices from recreating a removed holiday.
      await DatabaseService.queueUserSetting(
        _holidayCloudPath(uid, year, month, day),
        value: !remove,
      );
    } catch (_) {
      await prefs.setStringList(key, oldValues.toList());
      rethrow;
    }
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
    final prefs = await SharedPreferences.getInstance();
    final ot = <String, Map<String, double>>{};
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
          final months = raw['ot'];
          if (months is Map) {
            for (final entry in months.entries) {
              final key = '${entry.key}';
              if (validMonth(key)) ot[key] = decodeDays(entry.value, key);
            }
          }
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
    // Add local months missing from cloud; cloud values remain the base.
    final prefix = 'ot_${uid}_';
    for (final key in prefs.getKeys().where((key) => key.startsWith(prefix))) {
      final month = key.substring(prefix.length);
      if (!validMonth(month)) continue;
      final raw = prefs.getString(key);
      if (raw == null) continue;
      final decoded = decodeDays(jsonDecode(raw), month);
      final combined = ot.putIfAbsent(month, () => <String, double>{});
      for (final entry in decoded.entries) {
        combined.putIfAbsent(entry.key, () => entry.value);
      }
    }
    if (profile == null) {
      final cached = prefs.getString('profile_$uid');
      if (cached != null) {
        profile = _safeProfile(jsonDecode(cached) as Map);
      }
    }

    // Preserve the exact durable queue in the backup, without credentials.
    // Its operations are also applied to the consolidated OT/profile data.
    final pendingOperations = <Map<String, dynamic>>[];
    final rawQueue = prefs.getString('ot_pending_sync_$uid');
    if (rawQueue != null && rawQueue.isNotEmpty) {
      final decodedQueue = jsonDecode(rawQueue);
      if (decodedQueue is! Map) {
        throw const FormatException('Pending queue malformed; original queue preserved.');
      }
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
        pendingOperations.add(<String, dynamic>{
          'path': path,
          'operation': operation,
          if (operation != 'remove')
            'value': path == 'users/$uid/profile' && item['value'] is Map
                ? _safeProfile(item['value'] as Map)
                : item['value'],
        });
        if (path == 'users/$uid/profile' &&
            operation == 'update' &&
            item['value'] is Map) {
          profile = <String, dynamic>{
            ...?profile,
            ..._safeProfile(item['value'] as Map),
          };
        }
        final targetPathPrefix = 'users/$uid/settings/monthlyTargets/';
        if (path.startsWith(targetPathPrefix)) {
          final month = path.substring(targetPathPrefix.length);
          if (!validMonth(month)) continue;
          if (operation == 'remove') {
            cloudTargets.remove(month);
          } else {
            final hours = double.tryParse('${item['value']}');
            if (hours == null || !hours.isFinite || hours <= 0 || hours > 744) {
              throw const FormatException('Pending target value is invalid.');
            }
            cloudTargets[month] = hours;
          }
          continue;
        }
        final holidayPathPrefix = 'users/$uid/settings/holidays/';
        if (path.startsWith(holidayPathPrefix)) {
          final parts = path.substring(holidayPathPrefix.length).split('/');
          if (parts.length != 2 || !validMonth(parts[0])) continue;
          final date = parts[1];
          final dateParts = date.split('_');
          if (dateParts.length != 3 ||
              !OtEntryValidator.isValidDate(
                int.tryParse(dateParts[0]) ?? 0,
                int.tryParse(dateParts[1]) ?? 0,
                int.tryParse(dateParts[2]) ?? 0,
              )) throw const FormatException('Pending holiday date is invalid.');
          if (operation == 'remove' || item['value'] == false) {
            cloudHolidays.remove(date);
            cloudHolidayTombstones.add(date);
          } else if (item['value'] == true) {
            cloudHolidays.add(date);
            cloudHolidayTombstones.remove(date);
          } else {
            throw const FormatException('Pending holiday value is invalid.');
          }
          continue;
        }
        final pathPrefix = 'users/$uid/ot/';
        if (!path.startsWith(pathPrefix)) continue;
        final parts = path.substring(pathPrefix.length).split('/');
        if (parts.isEmpty || !validMonth(parts.first)) continue;
        if (parts.length == 1 && operation == 'remove') {
          ot.remove(parts.first);
        } else if (parts.length == 2) {
          final month = ot.putIfAbsent(parts[0], () => <String, double>{});
          if (operation == 'remove') {
            month.remove(parts[1]);
          } else if (operation == 'set') {
            final decoded = decodeDays({parts[1]: item['value']}, parts[0]);
            if (decoded.isEmpty) {
              throw const FormatException('Pending OT value is invalid.');
            }
            month.addAll(decoded);
          }
        }
      }
    }

    final targets = Map<String, double>.from(cloudTargets);
    final targetPrefix = 'ot_target_${uid}_';
    for (final key in prefs.getKeys().where((key) => key.startsWith(targetPrefix))) {
      final month = key.substring(targetPrefix.length);
      final value = prefs.getDouble(key);
      if (validMonth(month) && value != null && value.isFinite && value > 0 && value <= 744) {
        targets.putIfAbsent(month, () => value);
      }
    }
    final holidaysSet = Set<String>.from(cloudHolidays)
      ..addAll(prefs.getStringList('ot_holidays_$uid') ?? <String>[])
      ..removeAll(cloudHolidayTombstones);
    final holidays = holidaysSet.toList();
    final pendingPhoto = prefs.getString('ot_pending_profile_photo_$uid');
    final hasPendingPhoto = pendingPhoto != null && pendingPhoto.isNotEmpty;
    final complete = cloudComplete && !hasPendingPhoto;
    if (hasPendingPhoto) {
      reason = 'Profile Photo Upload Pending; ছবির মূল ফাইল JSON-এ নেই, তাই ব্যাকআপ আংশিক।';
    } else if (!complete && reason.isEmpty) {
      reason = 'সব প্রয়োজনীয় Cloud Data যাচাই করা যায়নি।';
    }

    return <String, dynamic>{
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
        if (rawDate is! String ||
            !RegExp(r'^(19|20|21)[0-9]{2}_(0[1-9]|1[0-2])_(0[1-9]|[12][0-9]|3[01])$').hasMatch(rawDate)) {
          throw const FormatException('Invalid holiday date');
        }
        final parts = rawDate.split('_');
        if (!OtEntryValidator.isValidDate(
          int.parse(parts[0]),
          int.parse(parts[1]),
          int.parse(parts[2]),
        )) {
          throw const FormatException('Invalid holiday calendar date');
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
              !['set', 'remove'].contains(operation)) {
            throw const FormatException('Invalid pending OT operation');
          }
          if (operation == 'set') {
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
  // Online-only, non-destructive restore: server transactions fill absent days.
  // Profile and avatar remain unchanged; profile metadata in backup is informational.
  static Future<int> restoreMissing(Map<String, dynamic> backup) async {
    final uid = account;
    final data = validatedBackup(backup, uid);
    if (!DatabaseService.isOnline || await DatabaseService.hasPendingChanges()) {
      throw StateError('Connect to the internet and sync pending changes first');
    }
    var restored = 0;
    for (final month in data.entries) {
      for (final day in month.value.entries) {
        if (account != uid || !DatabaseService.isOnline) throw StateError('Connection or account changed; safe to retry');
        final result = await FirebaseDatabase.instance.ref('users/$uid/ot/${month.key}/${day.key}').runTransaction((current) {
          if (current != null) return Transaction.abort();
          return Transaction.success(day.value);
        }, applyLocally: false).timeout(const Duration(seconds: 15));
        if (result.committed) restored++;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    if (account != uid) throw StateError('Account changed');
    final targets = backup['targets'];
    if (targets is Map) {
      for (final entry in targets.entries) {
        final month = '${entry.key}';
        final hours = double.tryParse('${entry.value}');
        final key = 'ot_target_${uid}_$month';
        if (!validMonth(month) ||
            hours == null ||
            !hours.isFinite ||
            hours <= 0 ||
            hours > 744 ||
            prefs.containsKey(key)) {
          continue;
        }
        final parts = month.split('_');
        final year = int.parse(parts[0]);
        final monthNumber = int.parse(parts[1]);
        final cloud = await DatabaseService.readCloudSettingResult(
          _targetCloudPath(uid, year, monthNumber),
        );
        if (!cloud.readable) {
          throw StateError('Cannot verify existing cloud target for $month');
        }
        if (!cloud.exists) await setTarget(year, monthNumber, hours);
      }
    }

    final holidays = backup['holidays'];
    if (holidays is List) {
      final localKey = 'ot_holidays_$uid';
      final values = (prefs.getStringList(localKey) ?? <String>[]).toSet();
      for (final item in holidays.whereType<String>()) {
        if (!RegExp(r'^(19|20|21)[0-9]{2}_\\d{2}_\\d{2}$').hasMatch(item)) {
          continue;
        }
        final parts = item.split('_');
        final year = int.parse(parts[0]);
        final month = int.parse(parts[1]);
        final day = int.parse(parts[2]);
        if (!OtEntryValidator.isValidDate(year, month, day) || values.contains(item)) {
          continue;
        }
        final path = 'users/$uid/settings/holidays/${parts[0]}_${parts[1]}/$item';
        final cloud = await DatabaseService.readCloudSettingResult(path);
        if (!cloud.readable) {
          throw StateError('Cannot verify existing cloud holiday $item');
        }
        if (cloud.exists) continue; // true record or false deletion tombstone
        await DatabaseService.queueUserSetting(
          path,
          value: true,
          onlyIfAbsent: true,
        );
        values.add(item);
      }
      final saved = await prefs.setStringList(localKey, values.toList());
      if (!saved) throw StateError('Could not persist restored holiday cache');
    }
    return restored;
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
