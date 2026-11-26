import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dhapp/screens/driving_mode_screen.dart';
import 'package:dhapp/services/driving_persona_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('DrivingPersonaService Tests', () {
    test('calculateSavingsForTrip computes correct fuel and CO2 savings', () {
      // 10 km trip with excellent eco score 90
      final savings = DrivingPersonaService.calculateSavingsForTrip(
        distanceKm: 10.0,
        overallScore: 90,
      );

      expect(savings['fuelSavedLiters'], isNotNull);
      expect(savings['co2SavedKg'], isNotNull);
      expect(savings['fuelSavedLiters']!, greaterThan(0.0));
      expect(savings['co2SavedKg']!, greaterThan(0.0));

      // CO2 saved should be approximately fuelSavedLiters * 2.31
      final expectedCo2 = savings['fuelSavedLiters']! * 2.31;
      expect((savings['co2SavedKg']! - expectedCo2).abs(), lessThan(0.05));
    });

    test('analyzeTelemetry classifies Eco Cruiser for smooth trips', () async {
      final trips = [
        TripLog(
          id: '1',
          date: 'Oct 31, 2026',
          duration: '15:00',
          distance: '8.5 km',
          avgSpeed: '42 km/h',
          overallScore: 94,
          accelerationScore: 95,
          brakingScore: 92,
          corneringScore: 90,
          speedScore: 95,
          harshBrakingCount: 0,
          hardAccelerationCount: 0,
          sharpTurnCount: 0,
          overspeedSeconds: 0,
          safetyLevel: 'Excellent',
        ),
        TripLog(
          id: '2',
          date: 'Oct 30, 2026',
          duration: '12:00',
          distance: '6.2 km',
          avgSpeed: '38 km/h',
          overallScore: 90,
          accelerationScore: 92,
          brakingScore: 88,
          corneringScore: 92,
          speedScore: 90,
          harshBrakingCount: 0,
          hardAccelerationCount: 0,
          sharpTurnCount: 0,
          overspeedSeconds: 0,
          safetyLevel: 'Excellent',
        ),
      ];

      final report = await DrivingPersonaService.analyzeTelemetry(trips);

      expect(report.persona.type, equals(DrivingPersonaType.ecoCruiser));
      expect(report.persona.name, equals('Eco Cruiser'));
      expect(report.overallEcoScore, greaterThanOrEqualTo(85));
      expect(report.currentStreak, equals(2));
      expect(report.fuelSavedLiters, greaterThan(0.0));
      expect(report.co2SavedKg, greaterThan(0.0));

      // Badges
      final ecoBadge = report.allBadges.firstWhere((b) => b.id == 'eco_cruiser');
      expect(ecoBadge.isUnlocked, isTrue);

      final featherBadge = report.allBadges.firstWhere((b) => b.id == 'feather_brake');
      expect(featherBadge.isUnlocked, isTrue);
    });

    test('analyzeTelemetry classifies Aggressive Accelerator for harsh throttle', () async {
      final trips = [
        TripLog(
          id: '1',
          date: 'Oct 31, 2026',
          duration: '10:00',
          distance: '5.0 km',
          avgSpeed: '55 km/h',
          overallScore: 62,
          accelerationScore: 50,
          brakingScore: 65,
          corneringScore: 70,
          speedScore: 68,
          harshBrakingCount: 3,
          hardAccelerationCount: 4,
          sharpTurnCount: 2,
          overspeedSeconds: 40,
          safetyLevel: 'Risky',
        ),
      ];

      final report = await DrivingPersonaService.analyzeTelemetry(trips);

      expect(report.persona.type, equals(DrivingPersonaType.aggressiveAccelerator));
      expect(report.persona.name, equals('Aggressive Accelerator'));
      expect(report.currentStreak, equals(0));
    });

    test('analyzeTelemetry classifies City Commuter for urban stop-and-go trips', () async {
      final trips = [
        TripLog(
          id: '1',
          date: 'Oct 31, 2026',
          duration: '25:00',
          distance: '7.0 km',
          avgSpeed: '25 km/h',
          overallScore: 78,
          accelerationScore: 78,
          brakingScore: 72,
          corneringScore: 82,
          speedScore: 88,
          harshBrakingCount: 2,
          hardAccelerationCount: 0,
          sharpTurnCount: 1,
          overspeedSeconds: 5,
          safetyLevel: 'Good',
        ),
      ];

      final report = await DrivingPersonaService.analyzeTelemetry(trips);

      expect(report.persona.type, equals(DrivingPersonaType.cityCommuter));
      expect(report.persona.name, equals('City Commuter'));
    });

    test('getDemoReport returns fully populated demo persona reports', () {
      final ecoDemo = DrivingPersonaService.getDemoReport(DrivingPersonaType.ecoCruiser);
      expect(ecoDemo.persona.name, equals('Eco Cruiser'));
      expect(ecoDemo.overallEcoScore, equals(94));
      expect(ecoDemo.co2SavedKg, greaterThan(5.0));
      expect(ecoDemo.currentStreak, equals(6));

      final cityDemo = DrivingPersonaService.getDemoReport(DrivingPersonaType.cityCommuter);
      expect(cityDemo.persona.name, equals('City Commuter'));
      expect(cityDemo.overallEcoScore, equals(79));

      final sprintDemo = DrivingPersonaService.getDemoReport(DrivingPersonaType.aggressiveAccelerator);
      expect(sprintDemo.persona.name, equals('Aggressive Accelerator'));
      expect(sprintDemo.overallEcoScore, equals(64));
    });
  });
}
