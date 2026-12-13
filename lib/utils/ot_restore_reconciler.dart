/// Prevents a delayed restore transaction from replacing a newer local edit.
class OtRestoreReconciler {
  static double? _validHours(Object? value) {
    final parsed = value is num
        ? value.toDouble()
        : double.tryParse(value?.toString() ?? '');
    if (parsed == null || !parsed.isFinite || parsed <= 0 || parsed > 24) {
      return null;
    }
    return parsed;
  }

  /// Adopt the cloud value only while the local cache still contains the
  /// exact value originally queued by backup restore. If the user edited the
  /// day after restore was queued, that newer local value remains authoritative.
  static bool shouldAdoptCloudValue({
    required Object? cachedValue,
    required Object? queuedValue,
    required Object? cloudValue,
  }) {
    final cached = _validHours(cachedValue);
    final queued = _validHours(queuedValue);
    final cloud = _validHours(cloudValue);
    return cached != null && queued != null && cloud != null && cached == queued;
  }
}
