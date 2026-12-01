import 'ot_cache_codec.dart';
import 'ot_entry_validator.dart';

/// Produces a validated, non-destructive OT backup view.
///
/// Cloud values take precedence for days present in both sources. Local cache
/// fills missing cloud days, and UID-scoped pending operations are then applied
/// in queue order so unsynchronized edits and deletions are represented.
class OtBackupMerger {
  static bool _validMonth(String value) =>
      RegExp(r'^(19\\d{2}|20\\d{2}|21\\d{2})_(0[1-9]|1[0-2])$')
          .hasMatch(value);

  static Map<String, Map<String, double>> merge({
    required Object? cloudOt,
    required Map<String, Map<String, double>> localOt,
    required Map<String, dynamic> pendingQueue,
    required String userId,
  }) {
    final result = <String, Map<String, double>>{};

    void mergeMonths(Object? source, {required bool cloudFirst}) {
      if (source is! Map) return;
      for (final entry in source.entries) {
        final month = entry.key.toString();
        if (!_validMonth(month)) continue;
        final parts = month.split('_');
        final year = int.parse(parts[0]);
        final monthNumber = int.parse(parts[1]);
        final decoded = OtCacheCodec.decodeHours(
          entry.value,
          year: year,
          month: monthNumber,
        );
        final target = result.putIfAbsent(month, () => <String, double>{});
        for (final day in decoded.entries) {
          if (cloudFirst) {
            target[day.key.toString()] = day.value;
          } else {
            target.putIfAbsent(day.key.toString(), () => day.value);
          }
        }
      }
    }

    mergeMonths(cloudOt, cloudFirst: true);
    mergeMonths(localOt, cloudFirst: false);

    final prefix = 'users/$userId/ot/';
    for (final entry in pendingQueue.entries) {
      final path = entry.key;
      if (!path.startsWith(prefix) || entry.value is! Map) continue;
      final parts = path.substring(prefix.length).split('/');
      final operation = Map<String, dynamic>.from(entry.value as Map);
      final action = operation['operation'];

      if (parts.length == 1 &&
          _validMonth(parts.first) &&
          action == 'remove') {
        result.remove(parts.first);
        continue;
      }
      if (parts.length != 2 || !_validMonth(parts.first)) continue;

      final month = parts[0];
      final day = int.tryParse(parts[1]);
      final monthParts = month.split('_');
      final year = int.parse(monthParts[0]);
      final monthNumber = int.parse(monthParts[1]);
      if (day == null || !OtEntryValidator.isValidDate(year, monthNumber, day)) {
        continue;
      }

      final monthData = result.putIfAbsent(month, () => <String, double>{});
      final dayKey = day.toString();
      if (action == 'remove') {
        monthData.remove(dayKey);
      } else if (action == 'set' || action == 'setIfAbsent') {
        if (action == 'setIfAbsent' && monthData.containsKey(dayKey)) {
          continue;
        }
        final rawHours = operation['value'];
        final hours = rawHours is num
            ? rawHours.toDouble()
            : double.tryParse(rawHours?.toString() ?? '');
        if (hours == null ||
            !hours.isFinite ||
            hours <= 0 ||
            hours > 24) {
          throw const FormatException('Pending OT value is invalid.');
        }
        monthData[dayKey] = hours;
      }
    }

    result.removeWhere((month, days) => days.isEmpty);
    return result;
  }
}
