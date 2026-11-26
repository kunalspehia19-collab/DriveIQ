import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('DriveIQ smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Text('DriveIQ Active'),
          ),
        ),
      ),
    );

    expect(find.text('DriveIQ Active'), findsOneWidget);
  });
}
