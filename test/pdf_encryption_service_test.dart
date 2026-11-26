import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dhapp/screens/driving_mode_screen.dart';
import 'package:dhapp/services/pdf_encryption_service.dart';
import 'package:dhapp/services/storage_location_service.dart';
import 'package:dhapp/services/trip_export_service.dart';
import 'package:dhapp/widgets/storage_picker_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  final sampleTrips = [
    TripLog(
      id: '101',
      date: 'Nov 25, 2026',
      duration: '25:10',
      distance: '14.6 km',
      avgSpeed: '42 km/h',
      overallScore: 91,
      accelerationScore: 90,
      brakingScore: 94,
      corneringScore: 89,
      speedScore: 92,
      harshBrakingCount: 0,
      hardAccelerationCount: 1,
      sharpTurnCount: 1,
      overspeedSeconds: 0,
      safetyLevel: 'Eco Cruiser',
      fuelSavedLiters: 0.45,
      co2SavedKg: 1.04,
    ),
  ];

  group('PDF Password Encryption & Verification Tests', () {
    test('buildDrivingReportPdfBytes creates standard R=3 RC4-128 encrypted PDF with user email password', () async {
      const emailPassword = 'Kunal@Secret99';

      final encryptedBytes = await TripExportService.buildDrivingReportPdfBytes(
        trips: sampleTrips,
        driverName: 'Kunal Rajput',
        driverEmail: 'kunal@example.com',
        encryptWithPassword: emailPassword,
      );

      final rawPdf = String.fromCharCodes(encryptedBytes);
      expect(rawPdf, contains('/Encrypt'));
      expect(rawPdf, contains('/Filter/Standard'));
      expect(rawPdf, contains('/V 2'));
      expect(rawPdf, contains('/R 3'));
      expect(rawPdf, contains('/Length 128'));

      // Correct email password unlocks the PDF
      expect(
        PdfEncryptionHelper.verifyPdfPassword(encryptedBytes, emailPassword),
        isTrue,
      );

      // Incorrect password is rejected
      expect(
        PdfEncryptionHelper.verifyPdfPassword(encryptedBytes, 'WrongPassword123'),
        isFalse,
      );
      expect(
        PdfEncryptionHelper.verifyPdfPassword(encryptedBytes, ''),
        isFalse,
      );
    });

    test('buildDrivingReportPdfBytes omits /Encrypt when encryptWithPassword is null', () async {
      final plainBytes = await TripExportService.buildDrivingReportPdfBytes(
        trips: sampleTrips,
        driverName: 'Kunal Rajput',
        driverEmail: 'kunal@example.com',
        encryptWithPassword: null,
      );

      final rawPdf = String.fromCharCodes(plainBytes);
      expect(rawPdf, isNot(contains('/Encrypt')));
      expect(rawPdf, startsWith('%PDF-'));
    });

    test('verifyEmailPassword validates against encrypted PDF bytes in offline fallback', () async {
      const emailPassword = 'DriverPass#2026';
      final encryptedBytes = await TripExportService.buildDrivingReportPdfBytes(
        trips: sampleTrips,
        driverName: 'Kunal Rajput',
        driverEmail: 'kunal@example.com',
        encryptWithPassword: emailPassword,
      );

      final badResult = await UserPdfPasswordService.verifyEmailPassword(
        user: null,
        enteredPassword: 'incorrect',
        encryptedPdfBytes: encryptedBytes,
      );
      expect(badResult.isValid, isFalse);
      expect(badResult.errorMessage, isNotNull);

      final okResult = await UserPdfPasswordService.verifyEmailPassword(
        user: null,
        enteredPassword: emailPassword,
        encryptedPdfBytes: encryptedBytes,
      );
      expect(okResult.isValid, isTrue);
    });
  });

  group('StoragePickerDialog Widget Tests', () {
    testWidgets('Shows Internal Storage and SD Card options and saves Internal Storage selection', (tester) async {
      String? selectedLabel;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (_) => StoragePickerDialog(
                      onLocationSaved: (val) => selectedLabel = val,
                    ),
                  );
                },
                child: const Text('Open Storage Picker'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Storage Picker'));
      await tester.pumpAndSettle();

      expect(find.text('Backup Storage Location'), findsOneWidget);
      expect(find.text('Internal Storage (Download/DriveIQ)'), findsOneWidget);
      expect(find.text('Choose Custom Internal Folder'), findsOneWidget);
      expect(find.textContaining('SD Card'), findsWidgets);

      await tester.tap(find.text('Internal Storage (Download/DriveIQ)'));
      await tester.pumpAndSettle();

      expect(selectedLabel, equals(StorageLocationService.defaultInternalDisplayPath));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(StorageLocationService.prefStorageType), equals('internal'));
      expect(prefs.getBool(StorageLocationService.prefStorageConfigured), isTrue);
    });
  });
}
