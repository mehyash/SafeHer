import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  final _db = FirebaseFirestore.instance;
  final _fcm = FirebaseMessaging.instance;

  /// Request permission and save the FCM token to Firestore.
  /// Call this on app start or login for both Girls and Guardians.
  Future<void> saveToken(String uid) async {
    try {
      // Request permission (iOS requires this)
      await _fcm.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      final token = await _fcm.getToken();
      if (token != null) {
        await _saveTokenToDb(uid, token);
      }

      // Listen for token refreshes
      _fcm.onTokenRefresh.listen((newToken) {
        _saveTokenToDb(uid, newToken);
      });
    } catch (e) {
      debugPrint('NotificationService: Failed to save token: $e');
    }
  }

  Future<void> _saveTokenToDb(String uid, String token) async {
    await _db.collection('users').doc(uid).collection('tokens').doc(token).set({
      'token': token,
      'platform': defaultTargetPlatform.toString(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Trigger the Cloud Function by creating a document in `sos_alerts`.
  Future<void> sendSosPushToGuardians({
    required String girlUid,
    required String girlName,
    required List<String> guardianUids,
    double? lat,
    double? lng,
  }) async {
    if (guardianUids.isEmpty) return;

    try {
      await _db.collection('sos_alerts').add({
        'girlUid': girlUid,
        'girlName': girlName,
        'guardianUids': guardianUids,
        'location': (lat != null && lng != null) ? {'lat': lat, 'lng': lng} : null,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('NotificationService: Failed to trigger SOS alert: $e');
    }
  }
}