/// Parses registration money/rate fields without silently coercing invalid
/// input to zero. Zero is valid; negative and non-finite values are not.
class ProfileInputValidator {
  static double? parseNonNegativeFinite(String input) {
    final value = double.tryParse(input.trim());
    if (value == null || !value.isFinite || value < 0) return null;
    return value;
  }
}
