import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dhapp/widgets/live_route_map_widget.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';

void main() {
  testWidgets('LiveRouteMapWidget renders HUD and map controls', (WidgetTester tester) async {
    final mockPosition = Position(
      latitude: 30.7333,
      longitude: 76.7794,
      timestamp: DateTime.now(),
      accuracy: 5.0,
      altitude: 300.0,
      altitudeAccuracy: 1.0,
      heading: 45.0,
      headingAccuracy: 1.0,
      speed: 15.0, // ~54 km/h
      speedAccuracy: 0.5,
    );

    final routePoints = [
      const LatLng(30.7330, 76.7790),
      const LatLng(30.7333, 76.7794),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 600,
            child: LiveRouteMapWidget(
              currentPosition: mockPosition,
              routePoints: routePoints,
              isTripActive: true,
              currentSpeedKmh: 54.0,
              speedLimitKmh: 60.0,
              totalDistanceMeters: 1500.0,
              secondsElapsed: 125,
            ),
          ),
        ),
      ),
    );

    await tester.pump();

    // Verify Speed HUD is visible
    expect(find.text('54 km/h'), findsOneWidget);

    // Verify Distance is formatted (1.5 km or 1.4 km)
    expect(find.text('1.5 km'), findsOneWidget);

    // Verify Duration (02:05)
    expect(find.text('02:05'), findsOneWidget);

    // Verify GPS tracking badge
    expect(find.textContaining('Tracking Live GPS'), findsOneWidget);
  });
}
