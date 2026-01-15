import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter/services.dart';

/// Centralized application configuration helper.
///
/// Exposes Google Maps/Places API key to Dart code for HTTP calls (Places, Geocoding).
/// Priority:
/// 1) --dart-define=GOOGLE_MAPS_API_KEY at build time
/// 2) Android/iOS native metadata via MethodChannel
/// 3) Empty string (feature disabled)
class AppConfig {
  static const String _defineKey = String.fromEnvironment('GOOGLE_MAPS_API_KEY');
  static const MethodChannel _channel = MethodChannel('com.safeher/config');

  static String? _cachedMapsKey;

  /// Returns the Google Maps API key usable for web service calls.
  static Future<String> getMapsApiKey() async {
    if (_cachedMapsKey != null) return _cachedMapsKey!;

    // Highest priority: dart-define
    if (_defineKey.isNotEmpty) {
      _cachedMapsKey = _defineKey;
      return _cachedMapsKey!;
    }

    // No key on web unless provided via dart-define
    if (kIsWeb) {
      _cachedMapsKey = '';
      return _cachedMapsKey!;
    }

    // Try platform channels for Android/iOS
    try {
      final key = await _channel.invokeMethod<String>('getApiKey');
      _cachedMapsKey = key ?? '';
      return _cachedMapsKey!;
    } catch (e) {
      // Fallback empty string; caller should handle gracefully
      debugPrint('AppConfig.getMapsApiKey failed: $e');
      _cachedMapsKey = '';
      return _cachedMapsKey!;
    }
  }
}

