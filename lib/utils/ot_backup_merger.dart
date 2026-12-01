/// Builds a consistent OT backup from cloud data or offline local caches.
///
/// Cloud data is authoritative when the read succeeds. Local cache is used as
/// a fallback only when the cloud read fails or the device is offline.
/// Durable queued OT operations are then overlaid so a backup includes the
/// user's latest unsynchronized edits and deletions.
class OtBackupMerger {
  static Map<String, dynamic> merge({
    required Object? cloudOt,
    required Map<String, Map<String, dynamic>> localOt,
    required Map<String, dynamic> pendingQueue,
    required String userId,
    required bool cloudReadSucceeded,
  }) {
    final result = <String, dynamic>{};
    final source = cloudReadSucceeded
        ? cloudOt
        : localOt;
    if (source is Map) {
      source.forEach((month, days) {
        if (days is Map) {
          result[month.toString()] = Map<String, dynamic>.from(days);
        }
      });
    }

    final prefix = 'users/$userId/ot/';
    for (final entry in pendingQueue.entries) {
      final path = entry.key;
      if (!path.startsWith(prefix)) continue;
      final parts = path.substring(prefix.length).split('/');
      if (parts.length != 2) continue;
      final month = parts[0];
      final day = int.tryParse(parts[1]);
      if (day == null || day < 1 || day > 31 || entry.value is! Map) {
        continue;
      }
      final operation = Map<String, dynamic>.from(entry.value as Map);
      final monthData = result.putIfAbsent(month, () => <String, dynamic>{});
      if (monthData is! Map) continue;
      if (operation['operation'] == 'remove') {
        monthData.remove(day.toString());
      } else if (operation['operation'] == 'set') {
        final rawHours = operation['value'];
        final hours = rawHours is num
            ? rawHours.toDouble()
            : double.tryParse(rawHours?.toString() ?? '');
        if (hours != null && hours.isFinite && hours > 0 && hours <= 24) {
          monthData[day.toString()] = hours;
        }
      }
    }

    result.removeWhere((month, days) => days is Map && days.isEmpty);
    return result;
  }
}
