import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user_profile.dart';
import 'database_service.dart';

/// Stores a short-lived, password-free registration draft so a newly created
/// Firebase account can recover its profile if the first local save fails.
class RegistrationRecoveryService {
  static String _emailKey(String email) =>
      'ot_registration_draft_email_${base64Url.encode(utf8.encode(email.trim().toLowerCase())).replaceAll('=', '')}';

  static String _uidKey(String uid) => 'ot_registration_draft_uid_$uid';

  static Future<void> saveDraft(String email, UserProfile profile) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _emailKey(email);
    // Never overwrite an earlier draft: it may be the only copy needed to
    // recover an account created just before a previous process crash.
    if (prefs.containsKey(key)) {
      throw StateError(
        'An existing registration recovery draft must be resolved by signing in first',
      );
    }
    final saved = await prefs.setString(
      key,
      jsonEncode(<String, dynamic>{'uid': null, 'profile': profile.toMap()}),
    );
    if (!saved) throw StateError('Could not persist registration recovery draft');
  }

  static Future<void> bindDraftToUid(
    String email,
    String uid,
    UserProfile profile,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final profileJson = jsonEncode(profile.toMap());
    final uidSaved = await prefs.setString(_uidKey(uid), profileJson);
    if (!uidSaved) throw StateError('Could not bind profile recovery to UID');
    final emailSaved = await prefs.setString(
      _emailKey(email),
      jsonEncode(<String, dynamic>{'uid': uid, 'profile': profile.toMap()}),
    );
    if (!emailSaved) {
      // UID-keyed draft is already durable and remains recoverable.
      throw StateError('UID recovery draft saved; email index update failed');
    }
  }

  static Future<UserProfile?> recoverForSignedInUser() async {
    final user = FirebaseAuth.instance.currentUser;
    final email = user?.email?.trim().toLowerCase();
    final uid = user?.uid;
    if (user == null || uid == null || email == null || email.isEmpty) return null;

    final prefs = await SharedPreferences.getInstance();
    String? raw = prefs.getString(_uidKey(uid));
    if (raw == null) {
      final emailRaw = prefs.getString(_emailKey(email));
      if (emailRaw != null) {
        try {
          final draft = jsonDecode(emailRaw) as Map;
          final draftProfile = draft['profile'];
          final draftUid = draft['uid'];

          // A crash can occur after Firebase creates the account but before
          // the local email draft is bound to its UID. Only the authenticated
          // account whose normalized email matches the draft may claim a
          // strictly unclaimed (uid == null) draft. A draft already bound to
          // another UID is never reassigned.
          if (draftUid == uid && draftProfile is Map) {
            raw = jsonEncode(draftProfile);
          } else if (draftUid == null && draftProfile is Map) {
            final candidate = UserProfile.fromMap(draftProfile);
            if (candidate.email.trim().toLowerCase() != email ||
                FirebaseAuth.instance.currentUser?.uid != uid ||
                FirebaseAuth.instance.currentUser?.email?.trim().toLowerCase() != email) {
              return null;
            }

            final profileJson = jsonEncode(candidate.toMap());
            final uidSaved = await prefs.setString(_uidKey(uid), profileJson);
            if (!uidSaved) return null;
            if (FirebaseAuth.instance.currentUser?.uid != uid) return null;

            // The UID-keyed copy is authoritative and durable even if this
            // secondary email index update fails.
            await prefs.setString(
              _emailKey(email),
              jsonEncode(<String, dynamic>{'uid': uid, 'profile': candidate.toMap()}),
            );
            raw = profileJson;
          }
        } catch (_) {
          return null;
        }
      }
    }
    if (raw == null) return null;

    try {
      final profile = UserProfile.fromMap(jsonDecode(raw) as Map);
      if (profile.email.trim().toLowerCase() != email) return null;
      if (FirebaseAuth.instance.currentUser?.uid != uid) return null;
      await DatabaseService.saveProfile(profile);
      if (FirebaseAuth.instance.currentUser?.uid != uid) return null;
      await prefs.remove(_uidKey(uid));
      await prefs.remove(_emailKey(email));
      return profile;
    } catch (_) {
      // Keep the draft for a later safe retry.
      return null;
    }
  }

  static Future<void> clearDraft(String email, {String? uid}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_emailKey(email));
    if (uid != null && uid.isNotEmpty) await prefs.remove(_uidKey(uid));
  }
}
