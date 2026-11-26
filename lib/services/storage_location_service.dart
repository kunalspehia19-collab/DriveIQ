import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class StorageVolumeStatus {
  final String internalFolderPath;
  final bool hasSdCard;
  final String? sdCardLabel;

  const StorageVolumeStatus({
    required this.internalFolderPath,
    required this.hasSdCard,
    this.sdCardLabel,
  });
}

class PickedStorageFolder {
  final String uri;
  final String volumeType; // 'internal' or 'sdcard'
  final String displayPath;

  const PickedStorageFolder({
    required this.uri,
    required this.volumeType,
    required this.displayPath,
  });
}

class SavedStorageFileResult {
  final bool success;
  final String uriOrPath;
  final String displayPath;
  final String? error;

  const SavedStorageFileResult({
    required this.success,
    required this.uriOrPath,
    required this.displayPath,
    this.error,
  });
}

/// Manages visible Internal Storage (`Download/DriveIQ`) and SD Card SAF folder
/// selection, saving, and reading across Android File Managers.
class StorageLocationService {
  static const MethodChannel _channel = MethodChannel('com.driveiq.app/storage');

  static const String prefStorageConfigured = 'storage_location_configured';
  static const String prefStorageType = 'backup_storage_type';
  static const String prefTreeUri = 'backup_tree_uri';
  static const String prefDisplayPath = 'backup_display_path';
  static const String prefCustomPath = 'backup_custom_path';
  static const String prefLastDownloadedPdfUri = 'last_downloaded_pdf_uri';
  static const String prefLastDownloadedPdfPath = 'last_downloaded_pdf_display_path';

  static const String defaultInternalDisplayPath = 'Internal Storage / Download / DriveIQ';

  static Future<StorageVolumeStatus> getStorageVolumes() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final result = await _channel.invokeMapMethod<String, dynamic>('getStorageVolumes');
        if (result != null) {
          return StorageVolumeStatus(
            internalFolderPath:
                (result['internalFolderPath'] as String?) ?? '/storage/emulated/0/Download/DriveIQ',
            hasSdCard: (result['hasSdCard'] as bool?) ?? false,
            sdCardLabel: result['sdCardLabel'] as String?,
          );
        }
      } catch (e) {
        debugPrint('getStorageVolumes error: $e');
      }
    }
    return const StorageVolumeStatus(
      internalFolderPath: '/storage/emulated/0/Download/DriveIQ',
      hasSdCard: false,
    );
  }

  /// Returns a user-friendly description of the currently selected visible folder.
  static Future<String> getCurrentStorageDisplayPath() async {
    final prefs = await SharedPreferences.getInstance();
    final savedDisplay = prefs.getString(prefDisplayPath);
    if (savedDisplay != null && savedDisplay.isNotEmpty) {
      return savedDisplay;
    }
    final customPath = prefs.getString(prefCustomPath);
    if (customPath != null && customPath.isNotEmpty) {
      return customPath;
    }
    final type = prefs.getString(prefStorageType);
    if (type == 'sdcard') {
      return 'SD Card (Tap to select folder)';
    }
    return defaultInternalDisplayPath;
  }

  static Future<String> getCurrentStorageType() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(prefStorageType) ?? 'internal';
  }

  /// Configures Internal Storage (`Download/DriveIQ`) and creates the visible folder
  /// so it appears immediately in the phone's File Manager.
  static Future<String> selectInternalDefaultFolder() async {
    String displayPath = defaultInternalDisplayPath;
    String folderPath = '/storage/emulated/0/Download/DriveIQ';

    if (!kIsWeb && Platform.isAndroid) {
      try {
        final result = await _channel.invokeMapMethod<String, dynamic>(
          'ensureInternalDriveIQFolder',
        );
        if (result != null) {
          folderPath = (result['path'] as String?) ?? folderPath;
          displayPath = (result['displayPath'] as String?) ?? displayPath;
        }
      } catch (e) {
        debugPrint('ensureInternalDriveIQFolder error: $e');
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefStorageType, 'internal');
    await prefs.remove(prefTreeUri);
    await prefs.setString(prefCustomPath, folderPath);
    await prefs.setString(prefDisplayPath, displayPath);
    await prefs.setBool(prefStorageConfigured, true);
    return displayPath;
  }

  /// Launches Android's native folder picker (`ACTION_OPEN_DOCUMENT_TREE`) so the user
  /// can choose any visible folder in Internal Storage or SD Card.
  static Future<PickedStorageFolder?> pickAndSaveCustomFolder({
    required bool preferSdCard,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'pickStorageDirectory',
        {'preferSdCard': preferSdCard},
      );
      if (result == null) return null;

      final uri = (result['uri'] as String?) ?? '';
      if (uri.isEmpty) return null;

      final volumeType = (result['volumeType'] as String?) ??
          (preferSdCard ? 'sdcard' : 'internal');
      final displayPath = (result['displayPath'] as String?) ??
          (preferSdCard ? 'SD Card / DriveIQ' : defaultInternalDisplayPath);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefStorageType, volumeType);
      await prefs.setString(prefTreeUri, uri);
      await prefs.setString(prefCustomPath, uri);
      await prefs.setString(prefDisplayPath, displayPath);
      await prefs.setBool(prefStorageConfigured, true);

      return PickedStorageFolder(
        uri: uri,
        volumeType: volumeType,
        displayPath: displayPath,
      );
    } catch (e) {
      debugPrint('pickAndSaveCustomFolder error: $e');
      return null;
    }
  }

  /// Saves bytes to the user's configured visible folder (Internal Storage `Download/DriveIQ`
  /// or picked SAF folder on Internal Storage / SD Card).
  static Future<SavedStorageFileResult> saveFileToVisibleStorage({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final treeUri = prefs.getString(prefTreeUri);
    final configuredDisplay =
        prefs.getString(prefDisplayPath) ?? defaultInternalDisplayPath;

    if (!kIsWeb && Platform.isAndroid) {
      try {
        final result = await _channel.invokeMapMethod<String, dynamic>(
          'saveFileToStorage',
          {
            'fileName': fileName,
            'bytes': bytes,
            'mimeType': mimeType,
            'treeUri': treeUri ?? '',
          },
        );
        if (result != null && result['success'] == true) {
          final uri = (result['uri'] as String?) ?? (result['path'] as String?) ?? '';
          final returnedDisplay = (result['displayPath'] as String?) ??
              '$configuredDisplay / $fileName';
          return SavedStorageFileResult(
            success: true,
            uriOrPath: uri,
            displayPath: returnedDisplay,
          );
        }
      } catch (e) {
        debugPrint('saveFileToStorage channel error: $e');
      }
    }

    // Fallback (tests / desktop / unexpected error)
    try {
      Directory? dir;
      if (!kIsWeb && Platform.isAndroid) {
        dir = await getExternalStorageDirectory();
      }
      dir ??= await getApplicationDocumentsDirectory();
      final driveIqDir = Directory('${dir.path}/DriveIQ');
      if (!await driveIqDir.exists()) {
        await driveIqDir.create(recursive: true);
      }
      final file = File('${driveIqDir.path}/$fileName');
      await file.writeAsBytes(bytes, flush: true);
      return SavedStorageFileResult(
        success: true,
        uriOrPath: file.path,
        displayPath: file.path,
      );
    } catch (e) {
      return SavedStorageFileResult(
        success: false,
        uriOrPath: '',
        displayPath: '',
        error: e.toString(),
      );
    }
  }

  static Future<Uint8List?> readFileBytes(String uriOrPath) async {
    if (uriOrPath.isEmpty) return null;
    if (!kIsWeb && Platform.isAndroid && uriOrPath.startsWith('content://')) {
      try {
        final bytes = await _channel.invokeMethod<Uint8List>(
          'readFileBytes',
          {'uriOrPath': uriOrPath},
        );
        return bytes;
      } catch (e) {
        debugPrint('readFileBytes channel error: $e');
        return null;
      }
    }
    try {
      final file = File(uriOrPath);
      if (await file.exists()) {
        return await file.readAsBytes();
      }
    } catch (e) {
      debugPrint('readFileBytes file error: $e');
    }
    return null;
  }

  static Future<bool> openPdfExternally(String uriOrPath) async {
    if (uriOrPath.isEmpty || kIsWeb || !Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'openPdfExternally',
        {'uriOrPath': uriOrPath},
      );
      return ok ?? false;
    } catch (e) {
      debugPrint('openPdfExternally error: $e');
      return false;
    }
  }
}

