import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dhapp/screens/windshield_hud_screen.dart';

void main() {
  testWidgets('WindshieldHudScreen renders telemetry and applies reflection transform',
      (WidgetTester tester) async {
    bool tripToggled = false;

    await tester.pumpWidget(
      MaterialApp(
        home: WindshieldHudScreen(
          initialSpeedKmh: 45.0,
          speedLimitKmh: 60.0,
          isTripActive: true,
          totalDistanceMeters: 3200.0,
          secondsElapsed: 185,
          onToggleTrip: () {
            tripToggled = true;
          },
        ),
      ),
    );

    await tester.pump();

    // 1. Verify ultra-large speed readout is displayed
    expect(find.text('45'), findsOneWidget);
    expect(find.text('KM/H'), findsOneWidget);

    // 2. Verify Speed Limit Badge (60 LIMIT)
    expect(find.text('60'), findsOneWidget);
    expect(find.text('LIMIT'), findsOneWidget);

    // 3. Verify Minimalist Telemetry: Distance and Time
    expect(find.text('3.2 KM'), findsOneWidget);
    expect(find.text('03:05'), findsOneWidget);

    // 4. Verify Active Trip Status
    expect(find.text('REC'), findsOneWidget);

    // 5. Verify Transform Widget exists with non-identity reflection matrix
    final transformFinder = find.byType(Transform);
    expect(transformFinder, findsWidgets);

    final Transform transformWidget = tester.widget<Transform>(transformFinder.first);
    expect(transformWidget.transform, isNot(equals(Matrix4.identity())));
    // Default is vertical flip: Matrix4.rotationX(pi)
    expect(transformWidget.transform, equals(Matrix4.rotationX(math.pi)));

    // 6. Test Mirror Toggle Button (Normal <-> Mirrored)
    expect(find.text('Mirrored'), findsOneWidget);
    await tester.tap(find.text('Mirrored'));
    await tester.pump();

    // After toggle, toolbar shows Normal and transform becomes identity
    expect(find.text('Normal'), findsOneWidget);
    final Transform toggledTransform = tester.widget<Transform>(transformFinder.first);
    expect(toggledTransform.transform, equals(Matrix4.identity()));

    // 7. Toggle back to Mirrored
    await tester.tap(find.text('Normal'));
    await tester.pump();
    expect(find.text('Mirrored'), findsOneWidget);

    // 8. Test Flip Axis Toggle (Vertical <-> Horizontal)
    expect(find.text('Vertical'), findsOneWidget);
    await tester.tap(find.text('Vertical'));
    await tester.pump();

    expect(find.text('Horizontal'), findsOneWidget);
    final Transform horizontalTransform = tester.widget<Transform>(transformFinder.first);
    expect(horizontalTransform.transform, equals(Matrix4.rotationY(math.pi)));

    // 9. Test Trip Control (Stop Button)
    expect(find.text('Stop'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(tripToggled, isTrue);
  });
}

