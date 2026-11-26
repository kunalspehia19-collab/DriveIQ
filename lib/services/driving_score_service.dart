import 'dart:async';
import 'dart:math' as math;
import 'package:sensors_plus/sensors_plus.dart';

class DrivingMetrics {
  final int overallScore; // 0 - 100
  final int accelerationScore;
  final int brakingScore;
  final int corneringScore;
  final int speedScore;
  final int harshBrakingCount;
  final int hardAccelerationCount;
  final int sharpTurnCount;
  final int overspeedSeconds;
  final String safetyLevel; // 'Excellent', 'Good', 'Risky'

  DrivingMetrics({
    required this.overallScore,
    required this.accelerationScore,
    required this.brakingScore,
    required this.corneringScore,
    required this.speedScore,
    required this.harshBrakingCount,
    required this.hardAccelerationCount,
    required this.sharpTurnCount,
    required this.overspeedSeconds,
    required this.safetyLevel,
  });
}

class DrivingScoreEngine {
  StreamSubscription<UserAccelerometerEvent>? _sensorSubscription;

  // Event Counters
  int _hardAccelerationEvents = 0;
  int _harshBrakingEvents = 0;
  int _sharpTurnEvents = 0;
  int _overspeedSeconds = 0;

  // Debouncing to avoid double counting same maneuver
  DateTime _lastAccelEvent = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastBrakeEvent = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastTurnEvent = DateTime.fromMillisecondsSinceEpoch(0);

  // Calibration and filter parameters
  double _filteredX = 0.0;
  double _filteredY = 0.0;
  final double _alpha = 0.8; // Low-pass filter factor

  void startTrip() {
    _hardAccelerationEvents = 0;
    _harshBrakingEvents = 0;
    _sharpTurnEvents = 0;
    _overspeedSeconds = 0;

    _sensorSubscription = userAccelerometerEventStream().listen((UserAccelerometerEvent event) {
      // Low-pass noise filter
      _filteredX = _alpha * _filteredX + (1 - _alpha) * event.x;
      _filteredY = _alpha * _filteredY + (1 - _alpha) * event.y;

      final now = DateTime.now();

      // 1. Hard Acceleration (+Y axis > 3.0 m/s²)
      if (_filteredY > 3.0 && now.difference(_lastAccelEvent).inMilliseconds > 1500) {
        _hardAccelerationEvents++;
        _lastAccelEvent = now;
      }

      // 2. Harsh Braking (-Y axis < -3.5 m/s²)
      if (_filteredY < -3.5 && now.difference(_lastBrakeEvent).inMilliseconds > 1500) {
        _harshBrakingEvents++;
        _lastBrakeEvent = now;
      }

      // 3. Sharp Cornering (|X axis| > 3.2 m/s²)
      if (_filteredX.abs() > 3.2 && now.difference(_lastTurnEvent).inMilliseconds > 1500) {
        _sharpTurnEvents++;
        _lastTurnEvent = now;
      }
    });
  }

  void registerSpeedTick(double speedKmh, double speedLimitKmh) {
    if (speedKmh > speedLimitKmh) {
      _overspeedSeconds++;
    }
  }

  DrivingMetrics calculateTripScore({required double distanceKm}) {
    double validDistance = distanceKm < 0.5 ? 0.5 : distanceKm;

    // Penalty Calculations using exponential decay per km: P = 100 * (1 - e^(-lambda * events / dist))
    double accelPenalty = 100 * (1 - math.exp(-0.15 * (_hardAccelerationEvents / validDistance)));
    double brakePenalty = 100 * (1 - math.exp(-0.20 * (_harshBrakingEvents / validDistance)));
    double turnPenalty = 100 * (1 - math.exp(-0.18 * (_sharpTurnEvents / validDistance)));
    double speedPenalty = 100 * (1 - math.exp(-0.02 * (_overspeedSeconds / validDistance)));

    int subAccelScore = (100 - accelPenalty).clamp(0, 100).toInt();
    int subBrakeScore = (100 - brakePenalty).clamp(0, 100).toInt();
    int subTurnScore = (100 - turnPenalty).clamp(0, 100).toInt();
    int subSpeedScore = (100 - speedPenalty).clamp(0, 100).toInt();

    // Weighted Combined Final Score
    double finalScore = (subBrakeScore * 0.35) +
        (subAccelScore * 0.25) +
        (subTurnScore * 0.20) +
        (subSpeedScore * 0.20);

    int roundedScore = finalScore.clamp(0, 100).round();

    String level = 'Risky';
    if (roundedScore >= 85) {
      level = 'Excellent';
    } else if (roundedScore >= 70) {
      level = 'Good';
    }

    return DrivingMetrics(
      overallScore: roundedScore,
      accelerationScore: subAccelScore,
      brakingScore: subBrakeScore,
      corneringScore: subTurnScore,
      speedScore: subSpeedScore,
      harshBrakingCount: _harshBrakingEvents,
      hardAccelerationCount: _hardAccelerationEvents,
      sharpTurnCount: _sharpTurnEvents,
      overspeedSeconds: _overspeedSeconds,
      safetyLevel: level,
    );
  }

  void stopTrip() {
    _sensorSubscription?.cancel();
  }
}