import 'dart:convert';

/// Pure validation helpers for the durable, UID-scoped pending-write queue.
class PendingSyncQueue {
  static Map<String, dynamic> decode(String? raw) {
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const FormatException('Queue root is not a map');
      }
      return Map<String, dynamic>.from(decoded);
    } catch (error) {
      // Never replace malformed pending data with an empty queue.
      throw FormatException(
        'Pending sync queue is malformed and the original data was preserved: $error',
      );
    }
  }

  static bool isOwnedPath(String path, String userId) {
    return path.startsWith('users/$userId/');
  }

  static bool sameOperation(Object? latest, Object? sent) {
    return jsonEncode(latest) == jsonEncode(sent);
  }

  static bool isPermissionDenied(Object? error) {
    final normalized = error.toString().toLowerCase();
    return normalized.contains('permission_denied') ||
        normalized.contains('permission-denied') ||
        normalized.contains('permission denied');
  }
}
