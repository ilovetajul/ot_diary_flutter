/// Pure codec for the per-month OT cache and Firebase values.
class OtCacheCodec {
  static Map<int, double> decodeHours(
    Object? raw, {
    int? year,
    int? month,
  }) {
    final result = <int, double>{};
    final entries = raw is Map
        ? raw
        : raw is List
            ? raw.asMap()
            : <dynamic, dynamic>{};
    final lastDay = year != null &&
            month != null &&
            year >= 1900 &&
            year <= 2100 &&
            month >= 1 &&
            month <= 12
        ? DateTime(year, month + 1, 0).day
        : 31;

    entries.forEach((key, value) {
      final day = int.tryParse(key.toString());
      final hours = value is num
          ? value.toDouble()
          : double.tryParse(value?.toString() ?? '');
      if (day != null &&
          day >= 1 &&
          day <= lastDay &&
          hours != null &&
          hours.isFinite &&
          hours > 0 &&
          hours <= 24) {
        result[day] = hours;
      }
    });
    return result;
  }

  static Map<String, dynamic> encodeHours(Map<int, double> data) {
    return data.map((key, value) => MapEntry(key.toString(), value));
  }
}
