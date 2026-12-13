/// Safely reconciles local restore caches after a queued set-if-absent
/// settings write discovers an already-existing authoritative cloud value.
class SettingsRestoreReconciler {
  static double? authoritativeTargetValue({
    required Object? cachedValue,
    required Object? queuedValue,
    required Object? cloudValue,
  }) {
    double? parse(Object? value) {
      final parsed = value is num
          ? value.toDouble()
          : double.tryParse(value?.toString() ?? '');
      if (parsed == null || !parsed.isFinite || parsed <= 0 || parsed > 744) {
        return null;
      }
      return parsed;
    }

    final cached = parse(cachedValue);
    final queued = parse(queuedValue);
    final cloud = parse(cloudValue);
    if (cached == null || queued == null || cloud == null || cached != queued) {
      return null;
    }
    return cloud;
  }

  /// A cloud tombstone removes a restored holiday only while the local cache
  /// still contains the value queued by restore. A later local removal wins.
  static bool shouldRemoveHoliday({
    required bool localContains,
    required Object? queuedValue,
    required Object? cloudValue,
  }) {
    return localContains && queuedValue == true && cloudValue == false;
  }
}
