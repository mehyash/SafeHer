import 'package:audioplayers/audioplayers.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:safeher/services/tts_service.dart';

/// Service to handle fake police call functionality using pre-generated audio.
///
/// The audio is synthesized server-side (Vertex AI / Cloud Function), stored in
/// Firebase Storage, and downloaded locally via TtsService. Playback is done
/// from the device file to avoid repeated cloud reads.
class FakeCallService {
  static final FakeCallService instance = FakeCallService._();
  FakeCallService._();

  final AudioPlayer _player = AudioPlayer();
  bool _initialized = false;
  bool _isPlaying = false;
  VoidCallback? _onComplete;

  static const double volume = 1.0;

  Future<void> _ensureInit() async {
    if (_initialized) return;
    _player.setVolume(volume);
    _player.onPlayerStateChanged.listen((state) {
      _isPlaying = state == PlayerState.playing;
    });
    _player.onPlayerComplete.listen((_) {
      _isPlaying = false;
      _onComplete?.call();
    });
    _initialized = true;
  }

  /// Generate (if needed) and play using cached audio file.
  /// Voice defaults to 'schedar' (male, Hindi, Vertex-equivalent mapping).
  Future<void> speak(String fallbackUserName, {String voice = 'schedar'}) async {
    await _ensureInit();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final displayName = (user.displayName != null && user.displayName!.trim().isNotEmpty)
        ? user.displayName!.trim()
        : fallbackUserName;

    try {
      final localPath = await TtsService.instance.ensureTtsReady(
        uid: user.uid,
        displayName: displayName,
        voice: voice,
      );

      await _player.stop();
      await _player.play(DeviceFileSource(localPath));
    } catch (e, st) {
      debugPrint('FakeCallService.speak error: $e\n$st');
      // Swallow to avoid crashing UI when backend/download fails
    }
  }

  Future<void> stop() async {
    await _player.stop();
  }

  Future<bool> get isSpeaking async => _isPlaying;

  void setCompletionHandler(VoidCallback onComplete) {
    _onComplete = onComplete;
  }

  Future<void> warmUp() async {
    await _ensureInit();
  }
}
