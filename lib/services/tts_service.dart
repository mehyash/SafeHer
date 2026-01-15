import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TtsService {
  TtsService._();
  static final TtsService instance = TtsService._();

  // Local notifications for download progress
  final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();
  bool _notifInitialized = false;

  static const _channelId = 'tts_downloads';
  static const _channelName = 'TTS Downloads';
  static const _notifId = 2001; // Stable ID to update/clear the same notification

  Future<void> _ensureNotifInit() async {
    if (_notifInitialized) return;
    const initAndroid = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initIOS = DarwinInitializationSettings();
    const init = InitializationSettings(android: initAndroid, iOS: initIOS);
    await _notifications.initialize(init);

    final androidPlugin = _notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      await androidPlugin.createNotificationChannel(const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: 'Download notifications for TTS voice',
        importance: Importance.low,
        playSound: false,
        showBadge: false,
      ));
    }
    _notifInitialized = true;
  }

  Future<void> _showDownloading({int? progress, int? maxProgress, bool isFirstTime = false}) async {
    await _ensureNotifInit();
    final title = 'fake voice call is downloading';
    final android = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: 'Download notifications for TTS voice',
      importance: Importance.low,
      priority: Priority.low,
      ongoing: true,
      onlyAlertOnce: true,
      showProgress: true,
      maxProgress: maxProgress ?? 0,
      progress: progress ?? 0,
      indeterminate: progress == null || maxProgress == null,
    );
    await _notifications.show(
      _notifId,
      title,
      progress != null && maxProgress != null ? '$progress / $maxProgress' : null,
      NotificationDetails(android: android),
    );
  }

  Future<void> _hideDownloading() async {
    if (!_notifInitialized) return;
    try {
      await _notifications.cancel(_notifId);
    } catch (_) {}
  }

  // Ensure the TTS file exists locally; if not, synthesize via callable and download it.
  Future<String> ensureTtsReady({
    required String uid,
    required String displayName,
    String? voice, // Voice can be passed in, otherwise we fetch from prefs
    bool isFirstTime = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final preferredVoice = voice ?? prefs.getString('tts_voice') ?? 'Male';
    final voiceId = preferredVoice.toLowerCase() == 'female' ? 'wavenet-b' : 'schedar';

    final localPath = await _localFilePath(uid: uid, voice: voiceId);
    final f = File(localPath);
    if (await f.exists() && await f.length() > 0) {
      debugPrint('TtsService: Using local file: $localPath');
      return localPath;
    }

    // Region-aligned callable (adjust region if you deploy elsewhere)
    final functions = FirebaseFunctions.instanceFor(region: 'us-central1');
    final callable = functions.httpsCallable('synthesizeUserTts');

    // Call backend to synthesize and get a signed URL
    final result = await callable.call(<String, dynamic>{
      'name': displayName,
      'voice': voiceId,
    });
    debugPrint('TtsService: synthesizeUserTts result: ${result.data}');

    final data = (result.data ?? {}) as Map;
    final alreadyGenerated = data['alreadyGenerated'] as bool? ?? false;

    await f.parent.create(recursive: true);

    // Prefer direct URL if provided; otherwise use inline base64 fallback.
    final String url = (data['downloadUrl'] as String?) ?? '';
    final String base64 = (data['audioBase64'] as String?) ?? '';

    if (url.isNotEmpty) {
      // Streamed download with progress for notification
      final client = http.Client();
      try {
        final req = http.Request('GET', Uri.parse(url));
        final resp = await client.send(req);
        if (resp.statusCode != 200) {
          throw Exception('Failed to download TTS: HTTP ${resp.statusCode}');
        }
        final total = resp.contentLength;
        int received = 0;
        final sink = f.openWrite();
        // Show notification with first-time indicator if applicable
        await _showDownloading(progress: null, maxProgress: null, isFirstTime: isFirstTime && !alreadyGenerated);
        await for (final chunk in resp.stream) {
          received += chunk.length;
          sink.add(chunk);
          if (total != null && total > 0) {
            await _showDownloading(progress: received, maxProgress: total, isFirstTime: isFirstTime && !alreadyGenerated);
          }
        }
        await sink.close();
      } finally {
        await _hideDownloading();
        client.close();
      }
    } else if (base64.isNotEmpty) {
      // Write inline audio to file - show notification for first-time downloads
      if (isFirstTime && !alreadyGenerated) {
        await _showDownloading(progress: null, maxProgress: null, isFirstTime: true);
      }
      final bytes = base64Decode(base64);
      await f.writeAsBytes(bytes, flush: true);
      if (isFirstTime && !alreadyGenerated) {
        await _hideDownloading();
      }
    } else {
      debugPrint('TtsService: No audio returned from synthesizeUserTts');
      throw Exception('No audio returned from synthesizeUserTts');
    }

    if (!await f.exists() || await f.length() == 0) {
      throw Exception('TTS file is empty');
    }
    return localPath;
  }

  Future<void> redownloadOnLogout({required String uid}) async {
    // Clear local files so next login re-downloads fresh (single read per session)
    for (final voice in const ['schedar', 'wavenet-b']) {
      final p = await _localFilePath(uid: uid, voice: voice);
      final f = File(p);
      if (await f.exists()) {
        try {
          await f.delete();
        } catch (_) {}
      }
    }
  }

  Future<String> getLocalPathIfExists({required String uid, String? voice}) async {
    final prefs = await SharedPreferences.getInstance();
    final preferredVoice = voice ?? prefs.getString('tts_voice') ?? 'Male';
    final voiceId = preferredVoice.toLowerCase() == 'female' ? 'wavenet-b' : 'schedar';
    final p = await _localFilePath(uid: uid, voice: voiceId);
    final f = File(p);
    return (await f.exists()) ? p : '';
  }

  Future<String> _localFilePath({required String uid, required String voice}) async {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/tts/$uid/police_message_${voice}.mp3';
  }
}