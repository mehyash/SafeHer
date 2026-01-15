import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:safeher/config/app_config.dart';

/// Lightweight Google Places helper using Nearby Search API.
/// Reads API key from --dart-define=GOOGLE_MAPS_API_KEY
class PlacesService {
  static String? _apiKeyCache;

  /// Basic place model used by the app.
  static List<Place> _parsePlaces(Map<String, dynamic> json, String type) {
    final results = (json['results'] as List?) ?? const [];
    return results.take(10).map((e) {
      final geom = (e['geometry'] as Map<String, dynamic>?)?['location'] as Map<String, dynamic>?;
      final lat = (geom?['lat'] as num?)?.toDouble();
      final lng = (geom?['lng'] as num?)?.toDouble();
      return Place(
        name: (e['name'] as String?) ?? 'Unknown',
        latitude: lat ?? 0,
        longitude: lng ?? 0,
        vicinity: (e['vicinity'] as String?) ?? (e['formatted_address'] as String?) ?? '',
        type: type,
      );
    }).where((p) => p.latitude != 0 && p.longitude != 0).toList();
  }

  /// Fetch nearby places for a single [type] around [lat],[lng].
  /// Example types: 'bus_station', 'gas_station', 'police'
  static Future<List<Place>> nearby({
    required double lat,
    required double lng,
    required String type,
    int radius = 1500,
  }) async {
    _apiKeyCache ??= await AppConfig.getMapsApiKey();
    if ((_apiKeyCache ?? '').isEmpty) {
      debugPrint('PlacesService: GOOGLE_MAPS_API_KEY missing. Skipping nearby search for type=$type');
      return const [];
    }
    try {
      final uri = Uri.https('maps.googleapis.com', '/maps/api/place/nearbysearch/json', {
        'location': '$lat,$lng',
        'radius': '$radius',
        'type': type,
        'key': _apiKeyCache!,
      });
      final res = await http.get(uri);
      if (res.statusCode != 200) {
        debugPrint('PlacesService: HTTP ${res.statusCode} ${res.body}');
        return const [];
      }
      final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      if ((json['status'] as String?) == 'REQUEST_DENIED') {
        debugPrint('PlacesService: REQUEST_DENIED ${json['error_message']}');
        return const [];
      }
      return _parsePlaces(json, type);
    } catch (e) {
      debugPrint('PlacesService.nearby error: $e');
      return const [];
    }
  }
}

class Place {
  final String name;
  final double latitude;
  final double longitude;
  final String vicinity;
  final String type;

  const Place({
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.vicinity,
    required this.type,
  });
}
