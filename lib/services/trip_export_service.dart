import 'dart:io';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/driving_mode_screen.dart';
import 'pdf_encryption_service.dart';
import 'storage_location_service.dart';

class DownloadedEncryptedPdfResult {
  final bool success;
  final String uriOrPath;
  final String displayPath;
  final String fileName;
  final Uint8List encryptedPdfBytes;
  final String? error;

  const DownloadedEncryptedPdfResult({
    required this.success,
    required this.uriOrPath,
    required this.displayPath,
    required this.fileName,
    required this.encryptedPdfBytes,
    this.error,
  });
}

class TripExportService {
  // CSV Export
  static Future<void> exportToCsv(List<TripLog> trips) async {
    if (trips.isEmpty) return;

    List<List<dynamic>> rows = [
      ['Trip ID', 'Date', 'Duration', 'Distance', 'Average Speed'],
    ];

    for (var trip in trips) {
      rows.add([
        trip.id,
        trip.date,
        trip.duration,
        trip.distance,
        trip.avgSpeed,
      ]);
    }

    String csvData = const ListToCsvConverter().convert(rows);

    final directory = await getTemporaryDirectory();
    final file = File(
      '${directory.path}/DriveIQ_Trips_${DateTime.now().millisecondsSinceEpoch}.csv',
    );
    await file.writeAsString(csvData);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: 'DriveIQ Trip History (CSV)',
      ),
    );
  }

  // Standard PDF Print/Export
  static Future<void> exportToPdf(List<TripLog> trips, String driverName) async {
    if (trips.isEmpty) return;

    final bytes = await buildDrivingReportPdfBytes(
      trips: trips,
      driverName: driverName,
      encryptWithPassword: null,
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => bytes,
      name: 'DriveIQ_Trips_Report.pdf',
    );
  }

  /// Generates a complete Driving Mode trip report PDF.
  /// When [encryptWithPassword] is non-empty, applies standard 128-bit RC4 PDF
  /// password encryption so the PDF requires that password to open.
  static Future<Uint8List> buildDrivingReportPdfBytes({
    required List<TripLog> trips,
    required String driverName,
    String driverEmail = '',
    String? encryptWithPassword,
  }) async {
    final pdf = pw.Document(
      version: PdfVersion.pdf_1_4,
      title: 'DriveIQ Driving Backup Report',
      author: driverName,
      creator: 'DriveIQ',
      subject: 'Encrypted Driving Mode Trip Logs',
    );

    if (encryptWithPassword != null && encryptWithPassword.isNotEmpty) {
      pdf.document.encryption = PdfStandardEncryption(
        pdf.document,
        userPassword: encryptWithPassword,
      );
    }

    final exportedAt = DateTime.now();
    final formattedTimestamp =
        '${exportedAt.year}-${exportedAt.month.toString().padLeft(2, '0')}-${exportedAt.day.toString().padLeft(2, '0')} '
        '${exportedAt.hour.toString().padLeft(2, '0')}:${exportedAt.minute.toString().padLeft(2, '0')}';

    final scoredTrips = trips.where((t) => t.overallScore != null).toList();
    final avgSafetyScore = scoredTrips.isEmpty
        ? null
        : (scoredTrips.map((t) => t.overallScore!).reduce((a, b) => a + b) /
                scoredTrips.length)
            .round();

    final totalFuelSaved = trips.fold<double>(
      0.0,
      (sum, t) => sum + (t.fuelSavedLiters ?? 0.0),
    );
    final totalCo2Saved = trips.fold<double>(
      0.0,
      (sum, t) => sum + (t.co2SavedKg ?? 0.0),
    );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (pw.Context context) {
          return [
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#0F172A'),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'DriveIQ Driving Logs Backup',
                        style: pw.TextStyle(
                          fontSize: 20,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#00E5FF'),
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'Driver: $driverName${driverEmail.isNotEmpty ? ' ($driverEmail)' : ''}',
                        style: const pw.TextStyle(
                          fontSize: 11,
                          color: PdfColors.white,
                        ),
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'Exported: $formattedTimestamp',
                        style: const pw.TextStyle(
                          fontSize: 10,
                          color: PdfColors.grey300,
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        encryptWithPassword != null && encryptWithPassword.isNotEmpty
                            ? 'Password Protected PDF'
                            : 'Driving Telemetry Report',
                        style: pw.TextStyle(
                          fontSize: 10,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#00E676'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 14),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                _buildPdfSummaryCard('Total Trips', '${trips.length}'),
                _buildPdfSummaryCard(
                  'Avg Safety Score',
                  avgSafetyScore != null ? '$avgSafetyScore / 100' : 'N/A',
                ),
                _buildPdfSummaryCard(
                  'Fuel Saved',
                  '${totalFuelSaved.toStringAsFixed(2)} L',
                ),
                _buildPdfSummaryCard(
                  'CO2 Saved',
                  '${totalCo2Saved.toStringAsFixed(2)} kg',
                ),
              ],
            ),
            pw.SizedBox(height: 16),
            pw.Text(
              'Recorded Driving Mode Trips',
              style: pw.TextStyle(
                fontSize: 14,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.blueGrey900,
              ),
            ),
            pw.SizedBox(height: 8),
            pw.TableHelper.fromTextArray(
              headers: [
                'Date',
                'Duration',
                'Distance',
                'Avg Speed',
                'Score',
                'Safety Level',
                'Events (B/A/T)',
              ],
              data: trips.map((trip) {
                final events =
                    '${trip.harshBrakingCount ?? 0}/${trip.hardAccelerationCount ?? 0}/${trip.sharpTurnCount ?? 0}';
                return [
                  trip.date,
                  trip.duration,
                  trip.distance,
                  trip.avgSpeed,
                  trip.overallScore != null ? '${trip.overallScore}/100' : '-',
                  trip.safetyLevel ?? 'Standard',
                  events,
                ];
              }).toList(),
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
                fontSize: 9,
              ),
              cellStyle: const pw.TextStyle(fontSize: 9),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
              rowDecoration: const pw.BoxDecoration(
                border: pw.Border(
                  bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
                ),
              ),
              cellAlignment: pw.Alignment.centerLeft,
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  static pw.Widget _buildPdfSummaryCard(String label, String value) {
    return pw.Expanded(
      child: pw.Container(
        margin: const pw.EdgeInsets.symmetric(horizontal: 3),
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          color: PdfColors.grey100,
          borderRadius: pw.BorderRadius.circular(6),
          border: pw.Border.all(color: PdfColors.grey300, width: 0.6),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              label,
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 3),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.blueGrey900,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Generates a password-encrypted PDF from Driving Mode logs and downloads it
  /// into the user's configured visible Internal Storage or SD Card folder.
  static Future<DownloadedEncryptedPdfResult> downloadEncryptedDrivingPdf({
    required List<TripLog> trips,
    required String driverName,
    required String driverEmail,
    required String pdfPassword,
  }) async {
    try {
      final encryptedBytes = await buildDrivingReportPdfBytes(
        trips: trips,
        driverName: driverName,
        driverEmail: driverEmail,
        encryptWithPassword: pdfPassword,
      );

      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
          '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
      final fileName = 'DriveIQ_Driving_Backup_$stamp.pdf';

      final saved = await StorageLocationService.saveFileToVisibleStorage(
        fileName: fileName,
        bytes: encryptedBytes,
        mimeType: 'application/pdf',
      );

      if (!saved.success) {
        return DownloadedEncryptedPdfResult(
          success: false,
          uriOrPath: '',
          displayPath: '',
          fileName: fileName,
          encryptedPdfBytes: encryptedBytes,
          error: saved.error ?? 'Could not save encrypted PDF.',
        );
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        StorageLocationService.prefLastDownloadedPdfUri,
        saved.uriOrPath,
      );
      await prefs.setString(
        StorageLocationService.prefLastDownloadedPdfPath,
        saved.displayPath,
      );

      return DownloadedEncryptedPdfResult(
        success: true,
        uriOrPath: saved.uriOrPath,
        displayPath: saved.displayPath,
        fileName: fileName,
        encryptedPdfBytes: encryptedBytes,
      );
    } catch (e) {
      return DownloadedEncryptedPdfResult(
        success: false,
        uriOrPath: '',
        displayPath: '',
        fileName: '',
        encryptedPdfBytes: Uint8List(0),
        error: e.toString(),
      );
    }
  }
}
