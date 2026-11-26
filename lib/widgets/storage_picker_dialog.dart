import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/storage_location_service.dart';

class StoragePickerDialog extends StatefulWidget {
  final bool isInitialSetup;
  final ValueChanged<String>? onLocationSaved;

  const StoragePickerDialog({
    super.key,
    this.isInitialSetup = false,
    this.onLocationSaved,
  });

  static Future<void> checkAndShow(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    final isConfigured =
        prefs.getBool(StorageLocationService.prefStorageConfigured) ?? false;

    if (!isConfigured && context.mounted) {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => const StoragePickerDialog(isInitialSetup: true),
      );
    }
  }

  @override
  State<StoragePickerDialog> createState() => _StoragePickerDialogState();
}

class _StoragePickerDialogState extends State<StoragePickerDialog> {
  String _currentPath = StorageLocationService.defaultInternalDisplayPath;
  String _currentType = 'internal';
  bool _hasSdCard = false;
  String? _sdCardLabel;
  bool _isBusy = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _loadStorageState();
  }

  Future<void> _loadStorageState() async {
    final currentPath = await StorageLocationService.getCurrentStorageDisplayPath();
    final currentType = await StorageLocationService.getCurrentStorageType();
    final volumes = await StorageLocationService.getStorageVolumes();
    if (!mounted) return;
    setState(() {
      _currentPath = currentPath;
      _currentType = currentType;
      _hasSdCard = volumes.hasSdCard;
      _sdCardLabel = volumes.sdCardLabel;
    });
  }

  Future<void> _chooseInternalDefault() async {
    setState(() {
      _isBusy = true;
      _statusMessage = null;
    });
    final displayPath = await StorageLocationService.selectInternalDefaultFolder();
    if (!mounted) return;
    widget.onLocationSaved?.call(displayPath);
    Navigator.of(context).pop(displayPath);
  }

  Future<void> _chooseCustomFolder({required bool preferSdCard}) async {
    setState(() {
      _isBusy = true;
      _statusMessage = null;
    });
    final picked = await StorageLocationService.pickAndSaveCustomFolder(
      preferSdCard: preferSdCard,
    );
    if (!mounted) return;
    if (picked != null) {
      widget.onLocationSaved?.call(picked.displayPath);
      Navigator.of(context).pop(picked.displayPath);
    } else {
      setState(() {
        _isBusy = false;
        _statusMessage =
            'No folder selected. Please select a folder where files should be visible.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF101726),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: const Color(0xFF00E5FF).withValues(alpha: 0.35),
          width: 1.2,
        ),
      ),
      title: const Row(
        children: [
          Icon(Icons.folder_open_rounded, color: Color(0xFF00E5FF)),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Backup Storage Location',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Where would you like to store your backups and encrypted PDF files? Chosen folders stay visible in your phone File Manager.',
              style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF161F33),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFF00E5FF).withValues(alpha: 0.25),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _currentType == 'sdcard'
                        ? 'Current Location (SD Card)'
                        : 'Current Location (Internal Storage)',
                    style: const TextStyle(
                      color: Color(0xFF00E5FF),
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _currentPath,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Option 1: Internal Storage (Visible Download/DriveIQ folder)
            _buildStorageOptionTile(
              icon: Icons.phone_android_rounded,
              accentColor: const Color(0xFF00E5FF),
              title: 'Internal Storage (Download/DriveIQ)',
              subtitle:
                  'Creates a visible "DriveIQ" folder inside Internal Storage > Download in your File Manager.',
              onTap: _isBusy ? null : _chooseInternalDefault,
            ),
            const SizedBox(height: 10),

            // Option 2: Internal Storage Custom Folder
            _buildStorageOptionTile(
              icon: Icons.create_new_folder_outlined,
              accentColor: const Color(0xFF82B1FF),
              title: 'Choose Custom Internal Folder',
              subtitle:
                  'Pick any folder on your phone\'s Internal Storage (e.g. Documents/DriveIQ).',
              onTap: _isBusy ? null : () => _chooseCustomFolder(preferSdCard: false),
            ),
            const SizedBox(height: 10),

            // Option 3: SD Card Folder
            _buildStorageOptionTile(
              icon: Icons.sd_card_rounded,
              accentColor: const Color(0xFF00E676),
              title: _hasSdCard && _sdCardLabel != null
                  ? 'SD Card ($_sdCardLabel)'
                  : 'SD Card (Select Folder)',
              subtitle: _hasSdCard
                  ? 'Pick or create a visible folder on your SD Card.'
                  : 'Select your SD Card or external storage folder from the system picker.',
              onTap: _isBusy ? null : () => _chooseCustomFolder(preferSdCard: true),
            ),

            if (_statusMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                _statusMessage!,
                style: const TextStyle(
                  color: Color(0xFFFFB300),
                  fontSize: 12,
                ),
              ),
            ],
            if (_isBusy) ...[
              const SizedBox(height: 14),
              const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    color: Color(0xFF00E5FF),
                    strokeWidth: 2.5,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (!widget.isInitialSetup)
          TextButton(
            onPressed: _isBusy ? null : () => Navigator.of(context).pop(),
            child: const Text('Close', style: TextStyle(color: Color(0xFF94A3B8))),
          ),
      ],
    );
  }

  Widget _buildStorageOptionTile({
    required IconData icon,
    required Color accentColor,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: const Color(0xFF17223B),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accentColor.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: accentColor, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 11,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white54),
            ],
          ),
        ),
      ),
    );
  }
}
