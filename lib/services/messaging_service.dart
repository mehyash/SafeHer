import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
  } catch (_) {}
}

class MessagingService {
  MessagingService._();
  static final instance = MessagingService._();

  final _messaging = FirebaseMessaging.instance;
  final _db = FirebaseFirestore.instance;
  final _local = FlutterLocalNotificationsPlugin();

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'sos_alerts',
    'SOS Alerts',
    description: 'Emergency notifications',
    importance: Importance.high,
    playSound: true,
  );

  Future<void> initLocalNotifications() async {
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    const initSettings = InitializationSettings(android: android, iOS: ios);
    await _local.initialize(initSettings);

    await _local
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(_channel);
  }

  Future<void> requestPermission() async {
    // iOS / macOS explicit permission
    if (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS) {
      final settings = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        announcement: false,
        criticalAlert: false,
        provisional: false,
      );
      debugPrint('FCM iOS permission status: ${settings.authorizationStatus}');
    }

    // Android 13+ requires POST_NOTIFICATIONS runtime permission.
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        // Check current status via OS and plugin diagnostics
        final androidImpl = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        final enabled = await androidImpl?.areNotificationsEnabled() ?? false;
        debugPrint('Android notifications enabled (areNotificationsEnabled): $enabled');

        // Request Android 13+ POST_NOTIFICATIONS via permission_handler
        if (!enabled) {
          final status = await Permission.notification.status;
          debugPrint('Android Permission.notification status: $status');
          if (!status.isGranted) {
            final res = await Permission.notification.request();
            debugPrint('Requested Android notification permission -> $res');
          }
        }
      } catch (e) {
        debugPrint('Android notifications permission check failed: $e');
      }
    }
  }

  Future<void> registerToken({required String uid}) async {
    try {
      final token = await _messaging.getToken();
      debugPrint('FCM token for $uid: ${token ?? 'null'}');
      if (token == null || token.isEmpty) return;
      final doc = _db.collection('users').doc(uid).collection('tokens').doc(token);
      await doc.set({
        'token': token,
        'platform': describeEnum(defaultTargetPlatform),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
        debugPrint('FCM token refreshed for $uid: $newToken');
        final ref = _db.collection('users').doc(uid).collection('tokens').doc(newToken);
        await ref.set({
          'token': newToken,
          'platform': describeEnum(defaultTargetPlatform),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });
    } catch (e) {
      debugPrint('registerToken error: $e');
    }
  }

  Future<void> setupForegroundHandlers() async {
    FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
      debugPrint('onMessage received: ${message.messageId} data=${message.data}');
      final notif = message.notification;
      if (notif != null && defaultTargetPlatform == TargetPlatform.android) {
        await _local.show(
          notif.hashCode,
          notif.title ?? 'Alert',
          notif.body ?? '',
          NotificationDetails(
            android: AndroidNotificationDetails(
              _channel.id,
              _channel.name,
              channelDescription: _channel.description,
              importance: Importance.high,
              priority: Priority.high,
              ticker: 'SOS',
            ),
          ),
        );
      }
    });

    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }
}
