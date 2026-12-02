class BackupSettingsMergeResult {
  const BackupSettingsMergeResult({
    required this.profile,
    required this.targets,
    required this.holidays,
    required this.holidayTombstones,
    required this.removedTargets,
  });

  final Map<String, dynamic>? profile;
  final Map<String, double> targets;
  final Set<String> holidays;
  final Set<String> holidayTombstones;
  final Set<String> removedTargets;
}

/// Applies queued settings to a backup view using the same precedence as the
/// Firebase queue: explicit writes/deletes win, while setIfAbsent never
/// replaces a value already present in Cloud.
class BackupSettingsMerger {
  static const _profileFields = {
    'name',
    'idNo',
    'basic',
    'allowance',
    'rate',
    'email',
  };

  static BackupSettingsMergeResult merge({
    required String userId,
    required Map<String, dynamic>? profile,
    required Map<String, double> cloudTargets,
    required Set<String> cloudHolidays,
    required Set<String> cloudHolidayTombstones,
    required Map<String, dynamic> pendingQueue,
  }) {
    Map<String, dynamic>? mergedProfile =
        profile == null ? null : Map<String, dynamic>.from(profile);
    final targets = Map<String, double>.from(cloudTargets);
    final holidays = Set<String>.from(cloudHolidays);
    final tombstones = Set<String>.from(cloudHolidayTombstones);
    final removedTargets = <String>{};

    final profileRoot = 'users/' + userId + '/profile';
    final profileFieldPrefix = profileRoot + '/';
    final targetPrefix = 'users/' + userId + '/settings/monthlyTargets/';
    final holidayPrefix = 'users/' + userId + '/settings/holidays/';

    for (final entry in pendingQueue.entries) {
      final path = entry.key;
      if (!path.startsWith('users/' + userId + '/') || entry.value is! Map) {
        continue;
      }
      final operation = Map<String, dynamic>.from(entry.value as Map);
      final action = operation['operation'];
      final value = operation['value'];

      if (path == profileRoot && action == 'update' && value is Map) {
        mergedProfile ??= <String, dynamic>{};
        mergedProfile.addAll(Map<String, dynamic>.from(value));
        continue;
      }

      if (path.startsWith(profileFieldPrefix)) {
        final field = path.substring(profileFieldPrefix.length);
        if (!_profileFields.contains(field)) continue;
        if (action == 'remove') {
          mergedProfile?.remove(field);
        } else if (action == 'setIfAbsent') {
          if (mergedProfile?[field] == null) {
            mergedProfile ??= <String, dynamic>{};
            mergedProfile[field] = value;
          }
        } else if (action == 'set') {
          mergedProfile ??= <String, dynamic>{};
          mergedProfile[field] = value;
        }
        continue;
      }

      if (path.startsWith(targetPrefix)) {
        final month = path.substring(targetPrefix.length);
        if (!RegExp(r'^(19\d{2}|20\d{2}|21\d{2})_(0[1-9]|1[0-2])$')
            .hasMatch(month)) {
          continue;
        }
        if (action == 'remove') {
          targets.remove(month);
          removedTargets.add(month);
        } else if (action == 'setIfAbsent') {
          if (!targets.containsKey(month)) {
            final hours = double.tryParse(value.toString());
            if (hours != null && hours.isFinite && hours > 0 && hours <= 744) {
              targets[month] = hours;
              removedTargets.remove(month);
            }
          }
        } else if (action == 'set') {
          final hours = double.tryParse(value.toString());
          if (hours != null && hours.isFinite && hours > 0 && hours <= 744) {
            targets[month] = hours;
            removedTargets.remove(month);
          }
        }
        continue;
      }

      if (path.startsWith(holidayPrefix)) {
        final parts = path.substring(holidayPrefix.length).split('/');
        if (parts.length != 2) continue;
        final monthPattern =
            RegExp(r'^(19\d{2}|20\d{2}|21\d{2})_(0[1-9]|1[0-2])$');
        final datePattern =
            RegExp(r'^(19|20|21)\d{2}_(0[1-9]|1[0-2])_(0[1-9]|[12]\d|3[01])$');
        if (!monthPattern.hasMatch(parts[0]) ||
            !datePattern.hasMatch(parts[1])) {
          continue;
        }
        final dateParts = parts[1].split('_');
        if (parts[1].substring(0, 7) != parts[0]) continue;
        final year = int.tryParse(dateParts[0]) ?? 0;
        final month = int.tryParse(dateParts[1]) ?? 0;
        final day = int.tryParse(dateParts[2]) ?? 0;
        final parsedDate = DateTime(year, month, day);
        if (parsedDate.year != year ||
            parsedDate.month != month ||
            parsedDate.day != day) {
          continue;
        }

        if (action == 'remove') {
          holidays.remove(parts[1]);
          tombstones.add(parts[1]);
        } else if (value is bool) {
          if (action == 'setIfAbsent' &&
              (holidays.contains(parts[1]) || tombstones.contains(parts[1]))) {
            continue;
          }
          if (value) {
            holidays.add(parts[1]);
            tombstones.remove(parts[1]);
          } else {
            holidays.remove(parts[1]);
            tombstones.add(parts[1]);
          }
        }
      }
    }

    return BackupSettingsMergeResult(
      profile: mergedProfile,
      targets: targets,
      holidays: holidays,
      holidayTombstones: tombstones,
      removedTargets: removedTargets,
    );
  }
}
