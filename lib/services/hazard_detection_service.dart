import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_tts/flutter_tts.dart';

class HazardDetectionService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static final FlutterTts _tts = FlutterTts();

  static StreamSubscription<AccelerometerEvent>? _accelerometerSubscription;
  static StreamSubscription<Position>? _positionSubscription;

  static bool _isListening = false;
  static DateTime _lastReportedTime = DateTime.now();
  static final Set<String> _warnedHazardIds = {}; // Avoid repeating alerts for the same hazard

  // Detection and warning thresholds
  static const double _potholeGForceThreshold = 18.0; // Vertical Z-axis impact threshold
  static const double _warningDistanceMeters = 200.0; // Proximity warning distance

  /// Start monitoring Z-axis impacts and proximity to crowdsourced hazards
  static Future<void> startService() async {
    if (_isListening) return;
    _isListening = true;
    _warnedHazardIds.clear();

    await _tts.setLanguage("en-US");
    await _tts.setSpeechRate(0.5);

    // 1. Detect potholes/bumps via Accelerometer Z-axis spikes
    _accelerometerSubscription = accelerometerEventStream().listen((AccelerometerEvent event) async {
      double totalAcceleration = math.sqrt(
        event.x * event.x + event.y * event.y + event.z * event.z,
      );

      if (totalAcceleration > _potholeGForceThreshold) {
        final now = DateTime.now();
        // 5-second cooldown to prevent double logging a single bump
        if (now.difference(_lastReportedTime).inSeconds > 5) {
          _lastReportedTime = now;
          await _reportHazardToFirebase(totalAcceleration);
        }
      }
    });

    // 2. Proximity radar checking nearby hazards in Firebase
    const locationSettings = LocationSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 10, // Check location every 10 meters
    );

    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).listen((Position position) {
      _checkNearbyHazards(position);
    });

    debugPrint("Hazard Detection Radar Active.");
  }

  /// Stop monitoring when trip finishes
  static Future<void> stopService() async {
    _isListening = false;
    await _accelerometerSubscription?.cancel();
    await _positionSubscription?.cancel();
    _accelerometerSubscription = null;
    _positionSubscription = null;
    debugPrint("Hazard Detection Radar Stopped.");
  }

  /// Upload detected bump coordinate to Firebase Firestore
  static Future<void> _reportHazardToFirebase(double impactValue) async {
    try {
      Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      await _firestore.collection('road_hazards').add({
        'latitude': position.latitude,
        'longitude': position.longitude,
        'type': 'Harsh Road Bump / Pothole',
        'severity': impactValue.toStringAsFixed(1),
        'timestamp': FieldValue.serverTimestamp(),
      });

      debugPrint("🚨 Hazard logged to Firebase at (${position.latitude},${position.longitude})");
      await _tts.speak("Road hazard detected and logged to DriveIQ network.");
    } catch (e) {
      debugPrint("Failed to upload hazard: \$e");
    }
  }

  /// Check nearby hazards from Firebase within 200m
  static Future<void> _checkNearbyHazards(Position currentPos) async {
    try {
      final QuerySnapshot snapshot = await _firestore
          .collection('road_hazards')
          .limit(100)
          .get();

      for (var doc in snapshot.docs) {
        final data = doc.data() as Map<String, dynamic>;
        double hazardLat = data['latitude'];
        double hazardLng = data['longitude'];
        String docId = doc.id;

        if (_warnedHazardIds.contains(docId)) continue;

        double distanceMeters = Geolocator.distanceBetween(
          currentPos.latitude,
          currentPos.longitude,
          hazardLat,
          hazardLng,
        );

        if (distanceMeters <= _warningDistanceMeters) {
          _warnedHazardIds.add(docId);
          String hazardType = data['type'] ?? 'Road Hazard';

          debugPrint("⚠️ PROXIMITY ALERT: $hazardType within${distanceMeters.toInt()}m!");
          await _tts.speak("Caution! \$hazardType reported 200 meters ahead!");
        }
      }
    } catch (e) {
      debugPrint("Error checking nearby hazards: \$e");
    }
  }
}