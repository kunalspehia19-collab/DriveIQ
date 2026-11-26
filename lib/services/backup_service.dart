import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:file_picker/file_picker.dart';

import '../screens/driving_mode_screen.dart';
import 'storage_location_service.dart';

class BackupService {
  static final LocalAuthentication _localAuth = LocalAuthentication();
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const String _keyAlias = 'driveiq_backup_aes_key';

  static Future<bool> authenticateUser(String reason) async {
    try {
      final bool canAuth =
          await _localAuth.canCheckBiometrics || await _localAuth.isDeviceSupported();
      if (!canAuth) return true;

      return await _localAuth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
        ),
      );
    } catch (e) {
      debugPrint('Biometric Auth Error: $e');
      return false;
    }
  }

  static Future<enc.Key> _getOrCreateKey() async {
    String? storedKey = await _secureStorage.read(key: _keyAlias);
    if (storedKey == null) {
      final newKey = enc.Key.fromSecureRandom(32);
      await _secureStorage.write(key: _keyAlias, value: newKey.base64);
      return newKey;
    }
    return enc.Key.fromBase64(storedKey);
  }

  static Future<String> _encryptData(String plainText) async {
    final key = await _getOrCreateKey();
    final iv = enc.IV.fromSecureRandom(16);
    final encrypter = enc.Encrypter(enc.AES(key));

    final encrypted = encrypter.encrypt(plainText, iv: iv);
    return jsonEncode({'iv': iv.base64, 'data': encrypted.base64});
  }

  static Future<String> _decryptData(String encryptedPayload) async {
    final key = await _getOrCreateKey();
    final Map<String, dynamic> decoded = jsonDecode(encryptedPayload);
    final iv = enc.IV.fromBase64(decoded['iv']);
    final encrypter = enc.Encrypter(enc.AES(key));

    return encrypter.decrypt64(decoded['data'], iv: iv);
  }

  static Future<String?> createBackup({
    required List<TripLog> trips,
    required List<TripLog> trashTrips,
    required BuildContext context,
  }) async {
    bool authenticated = await authenticateUser(
      'Authenticate with Fingerprint or Screen Lock to create backup',
    );
    if (!authenticated) return null;

    try {
      String exportJson = jsonEncode({
        'version': 1,
        'createdAt': DateTime.now().toIso8601String(),
        'trips': trips.map((t) => t.toJson()).toList(),
        'trash': trashTrips.map((t) => t.toJson()).toList(),
      });

      String encryptedPayload = await _encryptData(exportJson);
      final bytes = Uint8List.fromList(utf8.encode(encryptedPayload));

      final result = await StorageLocationService.saveFileToVisibleStorage(
        fileName: 'driveiq_encrypted_backup.diq',
        bytes: bytes,
        mimeType: 'application/octet-stream',
      );

      if (result.success) {
        debugPrint('Backup saved visibly at: ${result.displayPath}');
        return result.displayPath;
      }
      return null;
    } catch (e) {
      debugPrint('Backup Creation Error: $e');
      return null;
    }
  }

  static Future<Map<String, List<TripLog>>?> restoreBackup(BuildContext context) async {
    bool authenticated = await authenticateUser(
      'Authenticate with Fingerprint or Screen Lock to unlock and restore backup',
    );
    if (!authenticated) return null;

    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['diq', 'txt', 'json'],
        withData: true,
      );

      if (result != null) {
        String? encryptedContent;
        final picked = result.files.single;
        if (picked.path != null) {
          encryptedContent = await File(picked.path!).readAsString();
        } else if (picked.bytes != null) {
          encryptedContent = utf8.decode(picked.bytes!);
        }

        if (encryptedContent == null || encryptedContent.isEmpty) {
          return null;
        }

        String decryptedJson = await _decryptData(encryptedContent);
        Map<String, dynamic> data = jsonDecode(decryptedJson);

        List<TripLog> loadedTrips = (data['trips'] as List)
            .map((item) => TripLog.fromJson(item))
            .toList();

        List<TripLog> loadedTrash = (data['trash'] as List)
            .map((item) => TripLog.fromJson(item))
            .toList();

        return {
          'trips': loadedTrips,
          'trash': loadedTrash,
        };
      }
    } catch (e) {
      debugPrint('Restore Error: $e');
    }
    return null;
  }
}
