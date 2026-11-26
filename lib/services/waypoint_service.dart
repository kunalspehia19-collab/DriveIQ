import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MapWaypoint {
  final String title;
  final LatLng position;
  final IconData icon;
  final Color color;
  final String category; // 'home', 'petrol_pump', 'custom'
  final double distanceKm;
  final bool isEstimated;

  const MapWaypoint({
    required this.title,
    required this.position,
    required this.icon,
    this.color = const Color(0xFF00E5FF),
    required this.category,
    this.distanceKm = 0.0,
    this.isEstimated = false,
  });

  MapWaypoint copyWith({
    String? title,
    LatLng? position,
    IconData? icon,
    Color? color,
    String? category,
    double? distanceKm,
    bool? isEstimated,
  }) {
    return MapWaypoint(
      title: title ?? this.title,
      position: position ?? this.position,
      icon: icon ?? this.icon,
      color: color ?? this.color,
      category: category ?? this.category,
      distanceKm: distanceKm ?? this.distanceKm,
      isEstimated: isEstimated ?? this.isEstimated,
    );
  }
}

class WaypointService {
  static MapWaypoint? activeWaypoint;
  static final List<VoidCallback> _listeners = [];

  static const String _prefHomeLat = 'home_latitude';
  static const String _prefHomeLon = 'home_longitude';
  static const String _prefHomeConfirmed = 'home_is_user_confirmed';
  static const String _prefHomeLabel = 'home_label';

  static void addListener(VoidCallback listener) {
    if (!_listeners.contains(listener)) {
      _listeners.add(listener);
    }
  }

  static void removeListener(VoidCallback listener) {
    _listeners.remove(listener);
  }

  static void _notify() {
    for (final l in List.of(_listeners)) {
      l();
    }
  }

  static void setWaypoint(MapWaypoint waypoint) {
    activeWaypoint = waypoint;
    _notify();
  }

  static void clearWaypoint() {
    activeWaypoint = null;
    _notify();
  }

  static String formatDistance(double distanceKm) {
    final meters = (distanceKm * 1000).round();
    if (meters < 50) {
      return '0 m (At Location)';
    }
    if (meters < 1000) {
      return '$meters m';
    }
    return '${distanceKm.toStringAsFixed(1)} km';
  }

  /// Explicitly saves user's Home coordinates.
  static Future<MapWaypoint> setHomeCoordinates(
    double lat,
    double lon, {
    String label = 'Home',
    Position? currentPos,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_prefHomeLat, lat);
    await prefs.setDouble(_prefHomeLon, lon);
    await prefs.setBool(_prefHomeConfirmed, true);
    await prefs.setString(_prefHomeLabel, label);

    final distanceKm = currentPos != null
        ? Geolocator.distanceBetween(
              currentPos.latitude,
              currentPos.longitude,
              lat,
              lon,
            ) /
            1000.0
        : 0.0;

    final wp = MapWaypoint(
      title: label,
      position: LatLng(lat, lon),
      icon: Icons.home_rounded,
      color: const Color(0xFF00E5FF),
      category: 'home',
      distanceKm: distanceKm,
    );
    setWaypoint(wp);
    return wp;
  }

  /// Searches an address via OpenStreetMap Nominatim and sets it as Home.
  static Future<MapWaypoint?> searchAndSetHomeAddress(
    String query, {
    Position? currentPos,
  }) async {
    final clean = query.trim();
    if (clean.isEmpty) return null;

    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/search?format=json&limit=1&q=${Uri.encodeComponent(clean)}',
      );
      final response = await http
          .get(uri, headers: {'User-Agent': 'DriveIQ-Android/1.0'})
          .timeout(const Duration(seconds: 6));

      if (response.statusCode == 200) {
        final List<dynamic> results = jsonDecode(response.body);
        if (results.isNotEmpty) {
          final first = results.first as Map<String, dynamic>;
          final lat = double.tryParse(first['lat']?.toString() ?? '');
          final lon = double.tryParse(first['lon']?.toString() ?? '');
          if (lat != null && lon != null) {
            return await setHomeCoordinates(
              lat,
              lon,
              label: 'Home',
              currentPos: currentPos,
            );
          }
        }
      }
    } catch (e) {
      debugPrint('Nominatim home search error: $e');
    }
    return null;
  }

  /// Retrieves user's saved Home waypoint. If not confirmed yet, sets Home
  /// to the user's current real GPS position (0 m away, never a fake 2.2 km offset).
  static Future<MapWaypoint> getHomeWaypoint({Position? currentPos}) async {
    final prefs = await SharedPreferences.getInstance();
    final isConfirmed = prefs.getBool(_prefHomeConfirmed) ?? false;

    double? lat = isConfirmed ? prefs.getDouble(_prefHomeLat) : null;
    double? lon = isConfirmed ? prefs.getDouble(_prefHomeLon) : null;
    final label = prefs.getString(_prefHomeLabel) ?? 'Home';

    if (lat == null || lon == null) {
      if (currentPos != null) {
        lat = currentPos.latitude;
        lon = currentPos.longitude;
        await prefs.setDouble(_prefHomeLat, lat);
        await prefs.setDouble(_prefHomeLon, lon);
        await prefs.setBool(_prefHomeConfirmed, true);
        await prefs.setString(_prefHomeLabel, label);
      } else {
        // Fallback when GPS is unavailable (e.g. unit test / GPS disabled)
        return const MapWaypoint(
          title: 'Home',
          position: LatLng(30.7333, 76.7794),
          icon: Icons.home_rounded,
          color: Color(0xFF00E5FF),
          category: 'home',
          distanceKm: 0.0,
          isEstimated: true,
        );
      }
    }

    final baseLat = currentPos?.latitude ?? lat;
    final baseLon = currentPos?.longitude ?? lon;
    final distanceMeters = Geolocator.distanceBetween(baseLat, baseLon, lat, lon);
    final distanceKm = distanceMeters / 1000.0;

    return MapWaypoint(
      title: label,
      position: LatLng(lat, lon),
      icon: Icons.home_rounded,
      color: const Color(0xFF00E5FF),
      category: 'home',
      distanceKm: distanceKm,
    );
  }

  /// Queries real nearby petrol stations using OpenStreetMap Overpass API
  /// and Nominatim fallback, returning the closest actual petrol pump.
  static Future<MapWaypoint> findNearestPetrolPumpWaypoint({
    Position? currentPos,
  }) async {
    if (currentPos != null) {
      final overpassPump = await _queryOverpassNearestFuel(
        currentPos.latitude,
        currentPos.longitude,
      );
      if (overpassPump != null) {
        return overpassPump;
      }

      final nominatimPump = await _queryNominatimNearestFuel(
        currentPos.latitude,
        currentPos.longitude,
      );
      if (nominatimPump != null) {
        return nominatimPump;
      }
    }

    return getNearestPetrolPumpWaypoint(currentPos: currentPos);
  }

  static Future<MapWaypoint?> _queryOverpassNearestFuel(
    double userLat,
    double userLon,
  ) async {
    try {
      final query = '''
[out:json][timeout:6];
(
  node["amenity"="fuel"](around:6000,$userLat,$userLon);
  way["amenity"="fuel"](around:6000,$userLat,$userLon);
);
out center;
''';
      final response = await http
          .post(
            Uri.parse('https://overpass-api.de/api/interpreter'),
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded',
              'User-Agent': 'DriveIQ-Android/1.0',
            },
            body: 'data=${Uri.encodeComponent(query)}',
          )
          .timeout(const Duration(seconds: 6));

      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final elements = decoded['elements'] as List<dynamic>? ?? [];
      if (elements.isEmpty) return null;

      return _pickClosestFuelElement(elements, userLat, userLon);
    } catch (e) {
      debugPrint('Overpass fuel search error: $e');
      return null;
    }
  }

  /// Parses Overpass JSON elements and selects the geographically closest fuel station.
  static MapWaypoint? _pickClosestFuelElement(
    List<dynamic> elements,
    double userLat,
    double userLon,
  ) {
    MapWaypoint? closest;
    double minMeters = double.infinity;

    for (final raw in elements) {
      if (raw is! Map<String, dynamic>) continue;

      double? lat = (raw['lat'] as num?)?.toDouble();
      double? lon = (raw['lon'] as num?)?.toDouble();
      if (lat == null || lon == null) {
        final center = raw['center'] as Map<String, dynamic>?;
        lat = (center?['lat'] as num?)?.toDouble();
        lon = (center?['lon'] as num?)?.toDouble();
      }
      if (lat == null || lon == null) continue;

      final meters = Geolocator.distanceBetween(userLat, userLon, lat, lon);
      if (meters < minMeters) {
        minMeters = meters;
        final tags = raw['tags'] as Map<String, dynamic>? ?? {};
        final rawName = (tags['name'] ?? tags['brand'] ?? tags['operator'] ?? '')
            .toString()
            .trim();
        final stationTitle = rawName.isNotEmpty
            ? (rawName.toLowerCase().contains('petrol') ||
                    rawName.toLowerCase().contains('fuel') ||
                    rawName.toLowerCase().contains('pump')
                ? rawName
                : '$rawName Petrol Pump')
            : 'Nearest Petrol Pump';

        closest = MapWaypoint(
          title: stationTitle,
          position: LatLng(lat, lon),
          icon: Icons.local_gas_station_rounded,
          color: const Color(0xFFFFB300),
          category: 'petrol_pump',
          distanceKm: meters / 1000.0,
          isEstimated: false,
        );
      }
    }

    return closest;
  }

  static Future<MapWaypoint?> _queryNominatimNearestFuel(
    double userLat,
    double userLon,
  ) async {
    try {
      const delta = 0.05; // ~5.5 km search box around user
      final left = userLon - delta;
      final right = userLon + delta;
      final top = userLat + delta;
      final bottom = userLat - delta;

      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/search?format=json&limit=10&q=fuel&bounded=1&viewbox=$left,$top,$right,$bottom',
      );
      final response = await http
          .get(uri, headers: {'User-Agent': 'DriveIQ-Android/1.0'})
          .timeout(const Duration(seconds: 5));

      if (response.statusCode != 200) return null;
      final List<dynamic> results = jsonDecode(response.body);
      if (results.isEmpty) return null;

      MapWaypoint? closest;
      double minMeters = double.infinity;

      for (final raw in results) {
        if (raw is! Map<String, dynamic>) continue;
        final lat = double.tryParse(raw['lat']?.toString() ?? '');
        final lon = double.tryParse(raw['lon']?.toString() ?? '');
        if (lat == null || lon == null) continue;

        final meters = Geolocator.distanceBetween(userLat, userLon, lat, lon);
        if (meters < minMeters) {
          minMeters = meters;
          final displayName = (raw['name'] ?? raw['display_name'] ?? '')
              .toString()
              .split(',')
              .first
              .trim();
          final title =
              displayName.isNotEmpty ? displayName : 'Nearest Petrol Pump';

          closest = MapWaypoint(
            title: title,
            position: LatLng(lat, lon),
            icon: Icons.local_gas_station_rounded,
            color: const Color(0xFFFFB300),
            category: 'petrol_pump',
            distanceKm: meters / 1000.0,
            isEstimated: false,
          );
        }
      }
      return closest;
    } catch (e) {
      debugPrint('Nominatim fuel search error: $e');
      return null;
    }
  }

  /// Public test helper exposing Overpass fuel element parsing.
  @visibleForTesting
  static MapWaypoint? pickClosestFuelFromElements(
    List<dynamic> elements,
    double userLat,
    double userLon,
  ) =>
      _pickClosestFuelElement(elements, userLat, userLon);

  /// Fallback when offline or GPS unavailable.
  static MapWaypoint getNearestPetrolPumpWaypoint({Position? currentPos}) {
    final baseLat = currentPos?.latitude ?? 30.7333;
    final baseLon = currentPos?.longitude ?? 76.7794;

    final pumpLat = baseLat + 0.0025;
    final pumpLon = baseLon + 0.0020;

    final distanceMeters = Geolocator.distanceBetween(baseLat, baseLon, pumpLat, pumpLon);
    final distanceKm = distanceMeters / 1000.0;

    return MapWaypoint(
      title: 'Nearest Petrol Pump',
      position: LatLng(pumpLat, pumpLon),
      icon: Icons.local_gas_station_rounded,
      color: const Color(0xFFFFB300),
      category: 'petrol_pump',
      distanceKm: distanceKm,
      isEstimated: true,
    );
  }
}
