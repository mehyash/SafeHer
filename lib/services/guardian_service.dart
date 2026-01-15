import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'dart:math';

/// Firestore service to manage guardian -> girl links and email OTP flow.
/// NOTE: Email sending requires a backend (Cloud Function or third-party service).
/// This client generates the OTP, stores it in Firestore (expires in 10 minutes),
/// and logs it to the console for testing. Replace the debugPrint step with
/// a secure email delivery path when backend is ready.
class GuardianService {
  GuardianService._();
  static final instance = GuardianService._();

  final _db = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _linksCol(String guardianUid) =>
      _db.collection('guardian_links').doc(guardianUid).collection('links');

  CollectionReference<Map<String, dynamic>> _girlsCol(String guardianUid) =>
      _db.collection('users').doc(guardianUid).collection('girls');

  /// All incoming guardian requests for a girl user
  CollectionReference<Map<String, dynamic>> _girlRequestsCol(String girlUid) =>
      _db.collection('users').doc(girlUid).collection('guardian_requests');

  /// Stream girls linked under a guardian
  Stream<List<GirlRecord>> girlsStream({required String guardianUid}) => _girlsCol(guardianUid)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((snap) => snap.docs.map((d) => GirlRecord.fromJson(d.id, d.data())).toList());

  /// Stream guardians who have linked the given girl (reverse lookup)
  /// Uses a collectionGroup query across users/*/girls where girlUid == current girl's uid
  Stream<List<GuardianLinkRecord>> guardiansForGirlStream({required String girlUid}) => _db
      .collectionGroup('girls')
      .where('girlUid', isEqualTo: girlUid)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((snap) => snap.docs.map((d) {
            final data = d.data();
            final guardianUid = d.reference.parent.parent?.id;
            return GuardianLinkRecord.fromJson(
              id: d.id,
              guardianUid: guardianUid ?? 'unknown',
              json: data,
            );
          }).toList());

  /// Stream guardians for a girl based on accepted requests under the girl's document.
  /// This avoids collectionGroup read constraints and works with common security rules.
  /// Maps each accepted request to a GuardianLinkRecord-like view for UI reuse.
  Stream<List<GuardianLinkRecord>> acceptedGuardiansForGirlStream({required String girlUid}) {
    return _girlRequestsCol(girlUid)
        .where('status', isEqualTo: 'accepted')
        .snapshots()
        .asyncMap((snap) async {
      final records = <GuardianLinkRecord>[];
      for (final d in snap.docs) {
        final data = d.data();
        final guardianUid = (data['guardianUid'] as String?) ?? 'unknown';
        // Prefer latest phone/email from guardian profile if available
        String? phoneFromProfile;
        String? emailFromProfile;
        try {
          if (guardianUid != 'unknown') {
            final profile = await _db.collection('users').doc(guardianUid).get();
            final p = profile.data();
            phoneFromProfile = (p?['phone'] as String?)?.trim();
            emailFromProfile = (p?['email'] as String?)?.trim();
          }
        } catch (e) {
          debugPrint('acceptedGuardiansForGirlStream: profile read failed for $guardianUid: $e');
        }
        final phone = phoneFromProfile?.isNotEmpty == true
            ? phoneFromProfile
            : (data['guardianPhone'] as String?)?.trim();
        final email = emailFromProfile?.isNotEmpty == true
            ? emailFromProfile
            : (data['guardianEmail'] as String?)?.trim();
        records.add(
          GuardianLinkRecord(
            id: d.id,
            guardianUid: guardianUid,
            email: email,
            phone: phone,
            status: 'verified', // treat accepted link as verified for UI badge
            createdAt: (data['acceptedAt'] as Timestamp?)?.toDate() ?? (data['createdAt'] as Timestamp?)?.toDate(),
          ),
        );
      }
      return records;
    });
  }

  /// Stream incoming guardian requests for a girl
  Stream<List<GuardianRequest>> requestsForGirlStream({required String girlUid, bool onlyPending = true}) {
    Query<Map<String, dynamic>> q = _girlRequestsCol(girlUid).orderBy('createdAt', descending: true);
    if (onlyPending) q = q.where('status', isEqualTo: 'pending');
    return q.snapshots().map((s) => s.docs.map((d) => GuardianRequest.fromJson(d.id, d.data())).toList());
  }

  /// Create a guardian request for the specified girl (by email/phone)
  Future<void> requestGuardianAccess({
    required String guardianUid,
    required String girlEmail,
    required String girlPhone,
  }) async {
    // Verify the girl exists
    final girlProfile = await findGirlByEmailPhone(email: girlEmail, phone: girlPhone);
    if (girlProfile == null) {
      throw Exception('Girl not found. Ask her to sign up and complete profile.');
    }

    // Prevent duplicate links
    final alreadyLinked = await _isAlreadyLinked(
      guardianUid: guardianUid,
      girlUid: girlProfile.uid,
      email: girlEmail,
      phone: girlPhone,
    );
    if (alreadyLinked) {
      throw Exception('This girl is already linked to your account.');
    }

    // Check existing pending request
    final pending = await _girlRequestsCol(girlProfile.uid)
        .where('guardianUid', isEqualTo: guardianUid)
        .where('status', isEqualTo: 'pending')
        .limit(1)
        .get();
    if (pending.docs.isNotEmpty) {
      throw Exception('A pending request already exists.');
    }

    // Snapshot guardian profile to display on girl's side
    final guardianSnap = await _db.collection('users').doc(guardianUid).get();
    final gData = guardianSnap.data() ?? {};

    await _girlRequestsCol(girlProfile.uid).add({
      'guardianUid': guardianUid,
      'girlUid': girlProfile.uid,
      'girlEmail': girlProfile.email ?? girlEmail.trim(),
      'girlPhone': girlProfile.phone ?? girlPhone.trim(),
      'guardianName': (gData['name'] as String?)?.trim() ?? (gData['displayName'] as String?)?.trim(),
      'guardianEmail': (gData['email'] as String?)?.trim(),
      'guardianPhone': (gData['phone'] as String?)?.trim(),
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Accept a guardian request: create link under guardian's girls and mark request accepted
  Future<void> acceptRequest({required String girlUid, required String requestId}) async {
    final reqRef = _girlRequestsCol(girlUid).doc(requestId);
    await _db.runTransaction((tx) async {
      final snap = await tx.get(reqRef);
      if (!snap.exists) throw Exception('Request not found');
      final data = snap.data()!;
      if (data['status'] == 'accepted') return; // idempotent
      if (data['status'] == 'rejected') throw Exception('Request already rejected');

      final guardianUid = (data['guardianUid'] as String).trim();
      final girlEmail = data['girlEmail'] as String?;
      final girlPhone = data['girlPhone'] as String?;

      // Create link on guardian side
      final newLinkRef = _girlsCol(guardianUid).doc();
      tx.set(newLinkRef, {
        'email': girlEmail,
        'phone': girlPhone,
        'girlUid': girlUid,
        'status': 'verified',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      // Update request status
      tx.update(reqRef, {
        'status': 'accepted',
        'acceptedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Reject a guardian request
  Future<void> rejectRequest({required String girlUid, required String requestId}) async {
    await _girlRequestsCol(girlUid).doc(requestId).update({
      'status': 'rejected',
      'rejectedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Create and send an email OTP after validating the girl exists.
  /// Returns a tuple-like map with the created [linkId] and the raw [otp] (for testing/dev only).
  Future<Map<String, String>> createEmailOtp({
    required String guardianUid,
    required String girlEmail,
    required String girlPhone,
  }) async {
    // 1) Verify the girl exists in users collection
    final girlProfile = await findGirlByEmailPhone(email: girlEmail, phone: girlPhone);
    if (girlProfile == null) {
      throw Exception('Girl not found. Ask her to sign up and complete profile.');
    }

    // 2) Prevent duplicate links
    final alreadyLinked = await _isAlreadyLinked(
      guardianUid: guardianUid,
      girlUid: girlProfile.uid,
      email: girlEmail,
      phone: girlPhone,
    );
    if (alreadyLinked) {
      throw Exception('This girl is already linked to your account.');
    }

    final code = _generate6DigitOtp();
    final now = DateTime.now();
    final expiresAt = now.add(const Duration(minutes: 10));

    final ref = await _linksCol(guardianUid).add({
      'guardianUid': guardianUid,
      'girlEmail': girlEmail.trim(),
      'girlPhone': girlPhone.trim(),
      'girlUid': girlProfile.uid,
      'otp': code, // Replace with hash when backend arrives
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
      'otpExpiresAt': Timestamp.fromDate(expiresAt),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    // IMPORTANT: send the code via email using your backend.
    debugPrint('Email OTP (dev only) for $girlEmail: $code');

    return {'linkId': ref.id, 'otp': code};
  }

  /// Verify the entered OTP. If valid, persists the girl under guardian's subcollection.
  Future<bool> verifyEmailOtp({
    required String guardianUid,
    required String linkId,
    required String enteredOtp,
  }) async {
    final doc = await _linksCol(guardianUid).doc(linkId).get();
    if (!doc.exists) return false;
    final data = doc.data()!;
    final storedOtp = (data['otp'] as String?)?.trim();
    final expiresAt = (data['otpExpiresAt'] as Timestamp?)?.toDate();
    if (storedOtp == null || storedOtp.isEmpty) return false;
    if (expiresAt == null || DateTime.now().isAfter(expiresAt)) return false;
    if (storedOtp != enteredOtp.trim()) return false;

    final girlEmail = (data['girlEmail'] as String?)?.trim();
    final girlPhone = (data['girlPhone'] as String?)?.trim();
    final girlUid = (data['girlUid'] as String?)?.trim();

    // Add to guardian's girls subcollection
    await _db.runTransaction((tx) async {
      final linkRef = _linksCol(guardianUid).doc(linkId);
      tx.update(linkRef, {
        'status': 'verified',
        'verifiedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      final girlsRef = _girlsCol(guardianUid).doc();
      tx.set(girlsRef, {
        'email': girlEmail,
        'phone': girlPhone,
        'girlUid': girlUid,
        'status': 'verified',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });

    return true;
  }

  /// Resend a new OTP for an existing link (keeps same linkId).
  Future<String> resendEmailOtp({required String guardianUid, required String linkId}) async {
    final code = _generate6DigitOtp();
    final expiresAt = DateTime.now().add(const Duration(minutes: 10));
    final ref = _linksCol(guardianUid).doc(linkId);
    await ref.update({
      'otp': code,
      'otpExpiresAt': Timestamp.fromDate(expiresAt),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    // Send via backend in production
    debugPrint('Email OTP (resent, dev only) for link $linkId: $code');
    return code;
  }

  /// Find a girl user by email or phone (role must be 'girl').
  Future<_GirlProfile?> findGirlByEmailPhone({required String email, required String phone}) async {
    try {
      final emailTrim = email.trim();
      final phoneTrim = phone.trim();
      // 1) Try by email
      final byEmail = await _db
          .collection('users')
          .where('email', isEqualTo: emailTrim)
          .where('role', isEqualTo: 'girl')
          .limit(1)
          .get();
      if (byEmail.docs.isNotEmpty) {
        final d = byEmail.docs.first;
        return _GirlProfile(uid: d.id, email: d.data()['email'] as String?, phone: d.data()['phone'] as String?);
      }
      // 2) Fallback by phone
      final byPhone = await _db
          .collection('users')
          .where('phone', isEqualTo: phoneTrim)
          .where('role', isEqualTo: 'girl')
          .limit(1)
          .get();
      if (byPhone.docs.isNotEmpty) {
        final d = byPhone.docs.first;
        return _GirlProfile(uid: d.id, email: d.data()['email'] as String?, phone: d.data()['phone'] as String?);
      }
      return null;
    } catch (e) {
      debugPrint('GuardianService.findGirlByEmailPhone error: $e');
      rethrow;
    }
  }

  /// Checks if a girl is already linked under the guardian.
  Future<bool> _isAlreadyLinked({
    required String guardianUid,
    String? girlUid,
    String? email,
    String? phone,
  }) async {
    try {
      final col = _girlsCol(guardianUid);
      Query<Map<String, dynamic>> q = col;
      if (girlUid != null) {
        q = q.where('girlUid', isEqualTo: girlUid);
      } else if (email != null) {
        q = q.where('email', isEqualTo: email.trim());
      } else if (phone != null) {
        q = q.where('phone', isEqualTo: phone.trim());
      }
      final snap = await q.limit(1).get();
      return snap.docs.isNotEmpty;
    } catch (e) {
      debugPrint('GuardianService._isAlreadyLinked error: $e');
      return false;
    }
  }

  /// Update user location in Firestore
  Future<void> updateUserLocation(String uid, double lat, double lng) async {
    try {
      await _db.collection('users').doc(uid).update({
        'location': GeoPoint(lat, lng),
        'lastLocationUpdate': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('GuardianService.updateUserLocation error: $e');
    }
  }

  String _generate6DigitOtp() {
    final rng = Random.secure();
    final n = rng.nextInt(900000) + 100000; // 100000-999999
    return n.toString();
  }

  /// Fetches phone numbers for all guardians linked to [girlUid].
  ///
  /// Strategy (rules-friendly and reliable):
  /// 1) Read user's own subcollection users/{girlUid}/guardian_requests where status == 'accepted'
  ///    • Collect guardianPhone values directly if present
  ///    • Collect guardianUid for each accepted guardian
  /// 2) For each unique guardianUid, read users/{guardianUid}.phone as a fresher source
  /// 3) Return a de-duplicated list of non-empty phone numbers
  Future<List<String>> guardianUidsForGirlOnce({required String girlUid}) async {
    try {
      final reqs = await _girlRequestsCol(girlUid)
          .where('status', isEqualTo: 'accepted')
          .get();
      final uids = <String>{};
      for (final d in reqs.docs) {
        final data = d.data();
        final uid = (data['guardianUid'] as String?)?.trim();
        if (uid != null && uid.isNotEmpty) uids.add(uid);
      }
      return uids.toList();
    } catch (e) {
      debugPrint('guardianUidsForGirlOnce error: $e');
      return const [];
    }
  }

  Future<List<String>> guardianPhonesForGirlOnce({required String girlUid}) async {
    try {
      // 1) Load accepted requests under this girl's document
      final reqs = await _girlRequestsCol(girlUid)
          .where('status', isEqualTo: 'accepted')
          .get();

      final phones = <String>{};
      final guardianUids = <String>{};

      for (final d in reqs.docs) {
        final data = d.data();
        final p = (data['guardianPhone'] as String?)?.trim();
        if (p != null && p.isNotEmpty) phones.add(p);
        final uid = (data['guardianUid'] as String?)?.trim();
        if (uid != null && uid.isNotEmpty) guardianUids.add(uid);
      }

      // 2) For each guardianUid, read the latest phone from their user profile
      for (final uid in guardianUids) {
        try {
          final snap = await _db.collection('users').doc(uid).get();
          final data = snap.data();
          final phone = (data?['phone'] as String?)?.trim();
          if (phone != null && phone.isNotEmpty) phones.add(phone);
        } catch (e) {
          debugPrint('guardianPhonesForGirlOnce: profile read failed for $uid: $e');
        }
      }

      debugPrint('guardianPhonesForGirlOnce: resolved ${phones.length} phone(s) from accepted requests');
      return phones.toList();
    } catch (e) {
      debugPrint('guardianPhonesForGirlOnce error: $e');
      return const [];
    }
  }

  /// Creates an SOS alert document in Firestore.
  /// This triggers the Cloud Function `onSosAlertCreate` to send FCM notifications to guardians.
  Future<String> createSosAlert({
    required String girlUid,
    required String girlName,
    required List<String> guardianUids,
    double? lat,
    double? lng,
  }) async {
    final docRef = await _db.collection('sos_alerts').add({
      'girlUid': girlUid,
      'girlName': girlName,
      'guardianUids': guardianUids,
      'location': (lat != null && lng != null) ? {'lat': lat, 'lng': lng} : null,
      'status': 'active',
      'createdAt': FieldValue.serverTimestamp(),
    });
    return docRef.id;
  }
}

class GirlRecord {
  final String id;
  final String? girlUid;
  final String? email;
  final String? phone;
  final String status;
  final DateTime? createdAt;

  GirlRecord({required this.id, this.girlUid, this.email, this.phone, required this.status, this.createdAt});

  factory GirlRecord.fromJson(String id, Map<String, dynamic> json) => GirlRecord(
        id: id,
        girlUid: json['girlUid'] as String?,
        email: json['email'] as String?,
        phone: json['phone'] as String?,
        status: (json['status'] as String?) ?? 'pending',
        createdAt: (json['createdAt'] as Timestamp?)?.toDate(),
      );
}

class _GirlProfile {
  final String uid;
  final String? email;
  final String? phone;
  _GirlProfile({required this.uid, this.email, this.phone});
}

/// Record representing a guardian->girl link from the girl's perspective
class GuardianLinkRecord {
  final String id;
  final String guardianUid;
  final String? email;
  final String? phone;
  final String status;
  final DateTime? createdAt;

  GuardianLinkRecord({required this.id, required this.guardianUid, this.email, this.phone, required this.status, this.createdAt});

  factory GuardianLinkRecord.fromJson({required String id, required String guardianUid, required Map<String, dynamic> json}) =>
      GuardianLinkRecord(
        id: id,
        guardianUid: guardianUid,
        email: json['email'] as String?,
        phone: json['phone'] as String?,
        status: (json['status'] as String?) ?? 'verified',
        createdAt: (json['createdAt'] as Timestamp?)?.toDate(),
      );
}

/// Incoming request from a guardian to link with a girl
class GuardianRequest {
  final String id;
  final String guardianUid;
  final String? guardianName;
  final String? guardianEmail;
  final String? guardianPhone;
  final String status; // pending, accepted, rejected
  final DateTime? createdAt;

  GuardianRequest({
    required this.id,
    required this.guardianUid,
    this.guardianName,
    this.guardianEmail,
    this.guardianPhone,
    required this.status,
    this.createdAt,
  });

  factory GuardianRequest.fromJson(String id, Map<String, dynamic> json) => GuardianRequest(
        id: id,
        guardianUid: (json['guardianUid'] as String?) ?? 'unknown',
        guardianName: json['guardianName'] as String?,
        guardianEmail: json['guardianEmail'] as String?,
        guardianPhone: json['guardianPhone'] as String?,
        status: (json['status'] as String?) ?? 'pending',
        createdAt: (json['createdAt'] as Timestamp?)?.toDate(),
      );
}
