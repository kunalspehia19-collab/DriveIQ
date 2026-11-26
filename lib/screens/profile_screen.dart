import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:image_picker/image_picker.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

// Services, Models & Dialogs
import '../services/backup_service.dart';
import '../services/driving_persona_service.dart';
import '../services/pdf_encryption_service.dart';
import '../services/storage_location_service.dart';
import '../services/trip_export_service.dart';
import '../widgets/storage_picker_dialog.dart';
import 'driving_mode_screen.dart';

class ProfileScreen extends StatefulWidget {
  final String userName;
  final bool isDarkMode;
  final Function(bool) onThemeChanged;
  final Function(String) onNameUpdated;
  final VoidCallback onLogout;
  final List<TripLog> tripLogs;
  final void Function(List<TripLog> trips, List<TripLog> trash)? onTripsRestored;

  const ProfileScreen({
    super.key,
    required this.userName,
    required this.isDarkMode,
    required this.onThemeChanged,
    required this.onNameUpdated,
    required this.onLogout,
    this.tripLogs = const [],
    this.onTripsRestored,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  File? _profileImage;
  final ImagePicker _picker = ImagePicker();
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // AI Persona & Eco Safety State
  EcoSafetyReport? _ecoReport;
  bool _isLoadingReport = true;
  DrivingPersonaType? _previewOverrideType; // For testing and previewing different personas
  String _storageDisplayPath = StorageLocationService.defaultInternalDisplayPath;

  @override
  void initState() {
    super.initState();
    _loadEcoReport();
    _loadStorageLocationLabel();
  }

  Future<void> _loadStorageLocationLabel() async {
    final path = await StorageLocationService.getCurrentStorageDisplayPath();
    if (mounted) {
      setState(() => _storageDisplayPath = path);
    }
  }

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripLogs != widget.tripLogs) {
      _loadEcoReport();
    }
  }

  Future<void> _loadEcoReport() async {
    if (_previewOverrideType != null) {
      setState(() {
        _ecoReport = DrivingPersonaService.getDemoReport(_previewOverrideType!);
        _isLoadingReport = false;
      });
      return;
    }

    setState(() => _isLoadingReport = true);
    final report = await DrivingPersonaService.analyzeTelemetry(widget.tripLogs);
    if (mounted) {
      setState(() {
        _ecoReport = report;
        _isLoadingReport = false;
      });
    }
  }

  void _setPersonaPreview(DrivingPersonaType? type) {
    setState(() {
      _previewOverrideType = type;
      if (type == null) {
        _isLoadingReport = true;
      } else {
        _ecoReport = DrivingPersonaService.getDemoReport(type);
      }
    });
    if (type == null) {
      _loadEcoReport();
    }
  }

  // --- 1. PROFILE PICTURE SELECTION ---
  void _showImagePickerBottomSheet() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Wrap(
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library, color: Color(0xFF00E5FF)),
                title: const Text('Upload from Phone (Gallery)'),
                onTap: () {
                  Navigator.pop(context);
                  _pickImage(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt, color: Color(0xFF00E5FF)),
                title: const Text('Click Photo (Camera)'),
                onTap: () {
                  Navigator.pop(context);
                  _pickImage(ImageSource.camera);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final XFile? pickedFile = await _picker.pickImage(
        source: source,
        imageQuality: 80,
      );

      if (pickedFile != null) {
        setState(() {
          _profileImage = File(pickedFile.path);
        });
        _showSnackBar('Profile picture updated successfully!');
      }
    } catch (e) {
      _showSnackBar('Error selecting image: $e');
    }
  }

  // --- 2. EDIT NAME DIALOG ---
  void _showEditNameDialog() {
    TextEditingController nameController = TextEditingController(text: widget.userName);

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Change Display Name'),
          content: TextField(
            controller: nameController,
            decoration: const InputDecoration(
              labelText: 'Enter new name',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00E5FF)),
              onPressed: () async {
                String newName = nameController.text.trim();
                if (newName.isNotEmpty) {
                  try {
                    await _auth.currentUser?.updateDisplayName(newName);
                    widget.onNameUpdated(newName);
                    if (!context.mounted) return;
                    Navigator.pop(context);
                    _showSnackBar('Name updated successfully!');
                  } catch (e) {
                    _showSnackBar('Failed to update name: $e');
                  }
                }
              },
              child: const Text('Save', style: TextStyle(color: Colors.black)),
            ),
          ],
        );
      },
    );
  }

  // --- 3. THEME SELECTION DIALOG ---
  void _showThemeDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Choose App Theme'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: const Text('Dark Theme'),
                leading: Icon(
                  widget.isDarkMode ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: const Color(0xFF00E5FF),
                ),
                onTap: () {
                  widget.onThemeChanged(true);
                  Navigator.pop(context);
                },
              ),
              ListTile(
                title: const Text('Light Theme'),
                leading: Icon(
                  !widget.isDarkMode ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: const Color(0xFF00E5FF),
                ),
                onTap: () {
                  widget.onThemeChanged(false);
                  Navigator.pop(context);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  // --- 4. BACKUP, ENCRYPTED PDF EXPORT & RESTORE ACTIONS ---
  Future<List<TripLog>> _getAvailableDrivingTrips() async {
    if (widget.tripLogs.isNotEmpty) {
      return widget.tripLogs;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final tripsJson = prefs.getString('saved_trips_data');
      if (tripsJson != null && tripsJson.isNotEmpty) {
        final List<dynamic> decoded = jsonDecode(tripsJson);
        return decoded.map((item) => TripLog.fromJson(item)).toList();
      }
    } catch (_) {}
    return [];
  }

  Future<String?> _ensureUserEmailPasswordForPdf() async {
    final user = _auth.currentUser;
    if (user == null) {
      _showSnackBar('Please log in to export a password-encrypted PDF.');
      return null;
    }

    final cached = await UserPdfPasswordService.getStoredEmailPassword(user.uid);
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }

    if (!mounted) return null;
    final hasPasswordProvider = UserPdfPasswordService.hasEmailPasswordProvider(user);
    final controller = TextEditingController();
    String? errorMsg;
    bool isChecking = false;
    bool obscure = true;

    final verifiedPassword = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF101726),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: const Color(0xFF00E5FF).withValues(alpha: 0.4),
                ),
              ),
              title: const Row(
                children: [
                  Icon(Icons.lock_outline_rounded, color: Color(0xFF00E5FF)),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Confirm Email Password',
                      style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasPasswordProvider
                        ? 'Enter your email password for ${user.email ?? 'your account'} to encrypt this PDF:'
                        : 'Your account (${user.email ?? 'Google Sign-In'}) has no email password. Enter a password to encrypt and unlock your PDF:',
                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13, height: 1.35),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    obscureText: obscure,
                    autofocus: true,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: hasPasswordProvider ? 'Email Password' : 'PDF Password',
                      labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                      filled: true,
                      fillColor: const Color(0xFF161F33),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscure ? Icons.visibility : Icons.visibility_off,
                          color: Colors.white54,
                        ),
                        onPressed: () => setDialogState(() => obscure = !obscure),
                      ),
                    ),
                  ),
                  if (errorMsg != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      errorMsg!,
                      style: const TextStyle(color: Color(0xFFFF5252), fontSize: 12),
                    ),
                  ],
                  if (isChecking) ...[
                    const SizedBox(height: 12),
                    const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(color: Color(0xFF00E5FF), strokeWidth: 2),
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isChecking ? null : () => Navigator.of(dialogCtx).pop(null),
                  child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00E5FF)),
                  onPressed: isChecking
                      ? null
                      : () async {
                          final entered = controller.text.trim();
                          if (entered.isEmpty) {
                            setDialogState(() => errorMsg = 'Please enter your password.');
                            return;
                          }
                          if (hasPasswordProvider) {
                            setDialogState(() {
                              isChecking = true;
                              errorMsg = null;
                            });
                            final check = await UserPdfPasswordService.verifyEmailPassword(
                              user: user,
                              enteredPassword: entered,
                            );
                            if (!dialogCtx.mounted) return;
                            if (!check.isValid) {
                              setDialogState(() {
                                isChecking = false;
                                errorMsg = check.errorMessage ?? 'Incorrect email password.';
                              });
                              return;
                            }
                          } else {
                            await UserPdfPasswordService.saveEmailPasswordForUser(
                              uid: user.uid,
                              password: entered,
                            );
                          }
                          if (dialogCtx.mounted) {
                            Navigator.of(dialogCtx).pop(entered);
                          }
                        },
                  child: const Text(
                    'Confirm & Encrypt',
                    style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 300), controller.dispose);
    });

    return verifiedPassword;
  }

  Future<void> _promptPasswordAndOpenPdf({
    required String pdfUriOrPath,
    required String pdfDisplayPath,
    required List<TripLog> trips,
    Uint8List? cachedEncryptedBytes,
  }) async {
    final user = _auth.currentUser;
    final encryptedBytes =
        cachedEncryptedBytes ?? await StorageLocationService.readFileBytes(pdfUriOrPath);

    if (encryptedBytes == null || encryptedBytes.isEmpty) {
      _showSnackBar('Could not locate the downloaded PDF file in storage.');
      return;
    }

    if (!mounted) return;
    final controller = TextEditingController();
    String? errorMessage;
    bool isVerifying = false;
    bool obscure = true;

    final verified = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF101726),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: const Color(0xFF00E5FF).withValues(alpha: 0.45),
                  width: 1.5,
                ),
              ),
              title: const Row(
                children: [
                  Icon(Icons.picture_as_pdf_rounded, color: Color(0xFF00E5FF)),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Unlock Encrypted PDF',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Enter your email password (${user?.email ?? 'account email'}) to unlock and open this PDF:',
                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13, height: 1.4),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: controller,
                    obscureText: obscure,
                    autofocus: true,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Email Password',
                      labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                      prefixIcon: const Icon(Icons.lock_rounded, color: Color(0xFF00E5FF)),
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscure ? Icons.visibility : Icons.visibility_off,
                          color: Colors.white54,
                        ),
                        onPressed: () => setDialogState(() => obscure = !obscure),
                      ),
                      filled: true,
                      fillColor: const Color(0xFF161F33),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFF00E5FF), width: 1.8),
                      ),
                    ),
                  ),
                  if (errorMessage != null) ...[
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.error_outline, color: Color(0xFFFF5252), size: 16),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            errorMessage!,
                            style: const TextStyle(
                              color: Color(0xFFFF5252),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (isVerifying) ...[
                    const SizedBox(height: 12),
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
              actions: [
                TextButton(
                  onPressed: isVerifying ? null : () => Navigator.of(dialogCtx).pop(false),
                  child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00E5FF),
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.lock_open_rounded, size: 18),
                  label: const Text('Verify & Open', style: TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: isVerifying
                      ? null
                      : () async {
                          final entered = controller.text.trim();
                          setDialogState(() {
                            isVerifying = true;
                            errorMessage = null;
                          });

                          final result = await UserPdfPasswordService.verifyEmailPassword(
                            user: user,
                            enteredPassword: entered,
                            encryptedPdfBytes: encryptedBytes,
                          );

                          if (!dialogCtx.mounted) return;
                          if (!result.isValid) {
                            setDialogState(() {
                              isVerifying = false;
                              errorMessage = result.errorMessage ?? 'Incorrect email password!';
                            });
                            return;
                          }

                          Navigator.of(dialogCtx).pop(true);
                        },
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 300), controller.dispose);
    });

    if (verified != true || !mounted) return;

    final previewBytes = await TripExportService.buildDrivingReportPdfBytes(
      trips: trips,
      driverName: widget.userName,
      driverEmail: user?.email ?? '',
      encryptWithPassword: null,
    );

    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _UnlockedEncryptedPdfScreen(
          previewPdfBytes: previewBytes,
          encryptedPdfUriOrPath: pdfUriOrPath,
          displayPath: pdfDisplayPath,
        ),
      ),
    );
  }

  Future<void> _restoreEncryptedBackup() async {
    final trips = await _getAvailableDrivingTrips();
    final prefs = await SharedPreferences.getInstance();
    String? lastPdfUri = prefs.getString(StorageLocationService.prefLastDownloadedPdfUri);
    String? lastPdfDisplay =
        prefs.getString(StorageLocationService.prefLastDownloadedPdfPath);
    Uint8List? downloadedBytes;
    bool isDownloading = false;
    String? statusNote;

    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0D1322),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade700,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Row(
                      children: [
                        Icon(Icons.picture_as_pdf_rounded, color: Color(0xFF00E5FF), size: 26),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Driving Backup & Encrypted PDF',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Export all driving logs saved in Driving Mode as a password-encrypted PDF. Opening the PDF requires your email password.',
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12, height: 1.4),
                    ),
                    const SizedBox(height: 14),

                    // Saved Driving Data & Storage Info Card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF161F33),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFF00E5FF).withValues(alpha: 0.25),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${trips.length} Driving Trip(s) Saved',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              const Icon(Icons.verified_user_rounded,
                                  color: Color(0xFF00E676), size: 18),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Icon(Icons.folder_outlined,
                                  color: Color(0xFF00E5FF), size: 15),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Folder: $_storageDisplayPath',
                                  style: const TextStyle(
                                    color: Color(0xFF94A3B8),
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () async {
                                  await _changeStorageLocation();
                                  setSheetState(() {});
                                },
                                child: const Text(
                                  'Change',
                                  style: TextStyle(
                                    color: Color(0xFF00E5FF),
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (trips.isNotEmpty) ...[
                            const Divider(height: 14, color: Colors.white12),
                            ...trips.take(3).map(
                                  (t) => Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      '• ${t.date} — ${t.distance} (${t.duration}, ${t.avgSpeed})',
                                      style: const TextStyle(
                                        color: Color(0xFFCBD5E1),
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                ),
                            if (trips.length > 3)
                              Text(
                                '+ ${trips.length - 3} more trip(s)',
                                style: const TextStyle(color: Colors.grey, fontSize: 11),
                              ),
                          ],
                        ],
                      ),
                    ),

                    if (statusNote != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF00E676).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: const Color(0xFF00E676).withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          statusNote!,
                          style: const TextStyle(
                            color: Color(0xFF00E676),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),

                    // Primary Download Encrypted PDF Button
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF00E5FF),
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: isDownloading
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  color: Colors.black,
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.download_rounded),
                        label: Text(
                          isDownloading ? 'Encrypting & Downloading...' : 'Download Encrypted PDF',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        onPressed: isDownloading
                            ? null
                            : () async {
                                if (trips.isEmpty) {
                                  _showSnackBar(
                                    'No driving data saved yet. Complete a trip or restore a .diq backup first.',
                                  );
                                  return;
                                }
                                final pdfPassword = await _ensureUserEmailPasswordForPdf();
                                if (pdfPassword == null || pdfPassword.isEmpty) return;

                                setSheetState(() => isDownloading = true);
                                final res = await TripExportService.downloadEncryptedDrivingPdf(
                                  trips: trips,
                                  driverName: widget.userName,
                                  driverEmail: _auth.currentUser?.email ?? '',
                                  pdfPassword: pdfPassword,
                                );

                                if (!sheetCtx.mounted) return;
                                setSheetState(() {
                                  isDownloading = false;
                                  if (res.success) {
                                    lastPdfUri = res.uriOrPath;
                                    lastPdfDisplay = res.displayPath;
                                    downloadedBytes = res.encryptedPdfBytes;
                                    statusNote =
                                        'Downloaded encrypted PDF to:\n${res.displayPath}';
                                  }
                                });

                                if (!res.success) {
                                  _showSnackBar(res.error ?? 'Failed to download PDF.');
                                } else {
                                  _showSnackBar('Encrypted PDF saved to ${res.displayPath}');
                                }
                              },
                      ),
                    ),

                    if (lastPdfUri != null && lastPdfUri!.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF00E676),
                            side: const BorderSide(color: Color(0xFF00E676)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.lock_open_rounded),
                          label: const Text(
                            'Open Downloaded PDF (Verify Password)',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          onPressed: () {
                            Navigator.of(sheetCtx).pop();
                            _promptPasswordAndOpenPdf(
                              pdfUriOrPath: lastPdfUri!,
                              pdfDisplayPath: lastPdfDisplay ?? lastPdfUri!,
                              trips: trips,
                              cachedEncryptedBytes: downloadedBytes,
                            );
                          },
                        ),
                      ),
                    ],

                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: TextButton.icon(
                        icon: const Icon(Icons.restore_page_outlined, color: Colors.white70, size: 18),
                        label: const Text(
                          'Restore from .diq Encrypted File',
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                        onPressed: () async {
                          final restoredData = await BackupService.restoreBackup(context);
                          if (restoredData != null) {
                            final restoredTrips = restoredData['trips'] ?? [];
                            final restoredTrash = restoredData['trash'] ?? [];
                            widget.onTripsRestored?.call(restoredTrips, restoredTrash);
                            if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                            _showSnackBar(
                              'Restored ${restoredTrips.length} trip(s) & ${restoredTrash.length} trash item(s) successfully!',
                            );
                            _loadEcoReport();
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _changeStorageLocation() async {
    await showDialog<String>(
      context: context,
      builder: (ctx) => StoragePickerDialog(
        onLocationSaved: (newDisplayPath) {
          if (mounted) {
            setState(() => _storageDisplayPath = newDisplayPath);
            _showSnackBar('Backup folder set to: $newDisplayPath');
          }
        },
      ),
    );
    await _loadStorageLocationLabel();
  }

  // --- 5. RATE APP ---
  Future<void> _rateApp() async {
    final InAppReview inAppReview = InAppReview.instance;
    if (await inAppReview.isAvailable()) {
      inAppReview.requestReview();
    } else {
      inAppReview.openStoreListing();
    }
  }

  // --- 6. PRIVACY POLICY ---
  Future<void> _openPrivacyPolicy() async {
    final Uri url = Uri.parse('https://www.google.com/policies/privacy/');
    if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
      _showSnackBar('Could not open Privacy Policy');
    }
  }

  // --- 7. DELETE ACCOUNT PERMANENTLY ---
  void _confirmDeleteAccount() {
    final user = _auth.currentUser;
    if (user == null) return;

    final isGoogleUser = user.providerData.any((info) => info.providerId == 'google.com');
    final TextEditingController passwordController = TextEditingController();

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          title: const Text('Delete Account', style: TextStyle(color: Colors.redAccent)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Are you sure you want to delete your account permanently? This action cannot be undone.',
              ),
              if (!isGoogleUser) ...[
                const SizedBox(height: 16),
                const Text(
                  'Please re-enter your password to confirm:',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Password',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () async {
                try {
                  if (isGoogleUser) {
                    final GoogleSignIn googleSignIn = GoogleSignIn(
                      serverClientId: '86908314004-qtp7uflvvjleoddh302jo0u3lau1mudc.apps.googleusercontent.com',
                    );
                    final GoogleSignInAccount? googleUser = await googleSignIn.signIn();
                    if (googleUser != null) {
                      final GoogleSignInAuthentication googleAuth = await googleUser.authentication;
                      final String? idToken = googleAuth.idToken;
                      dynamic rawAuth = googleAuth;
                      final String? accessToken = rawAuth.accessToken as String?;

                      final AuthCredential credential = GoogleAuthProvider.credential(
                        accessToken: accessToken,
                        idToken: idToken,
                      );
                      await user.reauthenticateWithCredential(credential);
                    }
                  } else {
                    final password = passwordController.text.trim();
                    if (password.isEmpty) {
                      _showSnackBar('Please enter your password.');
                      return;
                    }
                    AuthCredential credential = EmailAuthProvider.credential(
                      email: user.email!,
                      password: password,
                    );
                    await user.reauthenticateWithCredential(credential);
                  }

                  await user.delete();

                  final GoogleSignIn googleSignIn = GoogleSignIn();
                  if (await googleSignIn.isSignedIn()) {
                    await googleSignIn.signOut();
                    await googleSignIn.disconnect();
                  }

                  if (!dialogCtx.mounted) return;
                  Navigator.pop(dialogCtx);
                  _showSnackBar('Your account has been permanently deleted.');
                } on FirebaseAuthException catch (e) {
                  _showSnackBar('Authentication failed: ${e.message}');
                } catch (e) {
                  _showSnackBar('Failed to delete account: $e');
                }
              },
              child: const Text('Delete Permanently', style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // --- 8. BADGE DETAILS MODAL ---
  void _showBadgeDetails(SafetyBadge badge) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF101726),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: badge.color.withValues(alpha: 0.15),
                  border: Border.all(
                    color: badge.isUnlocked ? badge.color : Colors.white24,
                    width: 2.5,
                  ),
                  boxShadow: badge.isUnlocked
                      ? [
                          BoxShadow(
                            color: badge.color.withValues(alpha: 0.35),
                            blurRadius: 20,
                            spreadRadius: 3,
                          )
                        ]
                      : null,
                ),
                child: Icon(
                  badge.icon,
                  size: 42,
                  color: badge.isUnlocked ? badge.color : Colors.grey,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                badge.title,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                badge.subtitle,
                style: TextStyle(
                  fontSize: 14,
                  color: badge.color,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white10),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.info_outline, size: 18, color: Colors.grey),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            badge.criteria,
                            style: const TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          badge.isUnlocked ? 'Status: Unlocked 🏆' : 'Status: In Progress',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: badge.isUnlocked ? const Color(0xFF00E676) : Colors.orangeAccent,
                          ),
                        ),
                        Text(
                          badge.progressLabel,
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: badge.progress,
                        backgroundColor: Colors.white10,
                        valueColor: AlwaysStoppedAnimation<Color>(badge.color),
                        minHeight: 6,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00E5FF),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Awesome', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = _ecoReport;
    final persona = report?.persona ?? DrivingPersonaService.calibratingPersona;
    final Color personaColor = persona.primaryColor;

    return Scaffold(
      backgroundColor: const Color(0xFF060B18),
      appBar: AppBar(
        title: const Text('Driver Profile & Eco IQ', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 12.0),
        child: Column(
          children: [
            // --- USER HEADER WITH PROFILE PICTURE ---
            GestureDetector(
              onTap: _showImagePickerBottomSheet,
              child: Stack(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: personaColor.withValues(alpha: 0.35),
                          blurRadius: 22,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: CircleAvatar(
                      radius: 50,
                      backgroundColor: const Color(0xFF131C2E),
                      backgroundImage: _profileImage != null ? FileImage(_profileImage!) : null,
                      child: _profileImage == null
                          ? const Icon(Icons.person, size: 60, color: Color(0xFF00E5FF))
                          : null,
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: personaColor,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.camera_alt, color: Colors.black, size: 16),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // Display Name & Edit Icon
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  widget.userName,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                IconButton(
                  icon: const Icon(Icons.edit, size: 18, color: Color(0xFF00E5FF)),
                  onPressed: _showEditNameDialog,
                ),
              ],
            ),

            // Driver Rank & XP Badge
            if (report != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                decoration: BoxDecoration(
                  color: personaColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: personaColor.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.shield_rounded, size: 14, color: personaColor),
                    const SizedBox(width: 6),
                    Text(
                      '${report.driverRank} • ${report.currentXp} XP',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: personaColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 20),

            // --- 1. GAMIFIED AI DRIVING PERSONA HERO CARD ---
            _buildDrivingPersonaHeroCard(persona, report),

            const SizedBox(height: 18),

            // --- 2. ECO SAFETY SCORE & PLANET SAVINGS DASHBOARD ---
            _buildEcoSafetyDashboard(report),

            const SizedBox(height: 18),

            // --- 3. TELEMETRY HABIT BREAKDOWN ---
            _buildTelemetryRadarCard(report),

            const SizedBox(height: 18),

            // --- 4. VISUAL SAFETY BADGES SHOWCASE ---
            _buildSafetyBadgesSection(report),

            const SizedBox(height: 25),

            // --- SECTION HEADER: APP SETTINGS & DATA ---
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'DATA & PREFERENCES',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                  color: Colors.grey,
                ),
              ),
            ),
            const SizedBox(height: 10),

            _buildProfileTile(
              icon: Icons.restore_page_outlined,
              title: 'Restore Encrypted Backup',
              subtitle: 'Export & download password-protected PDF or restore logs',
              onTap: _restoreEncryptedBackup,
            ),

            _buildProfileTile(
              icon: Icons.sd_storage_outlined,
              title: 'Backup Storage Location',
              subtitle: _storageDisplayPath,
              onTap: _changeStorageLocation,
            ),

            _buildProfileTile(
              icon: Icons.palette_outlined,
              title: 'App Theme',
              subtitle: widget.isDarkMode ? 'Dark Theme' : 'Light Theme',
              onTap: _showThemeDialog,
            ),

            _buildProfileTile(
              icon: Icons.star_rate_outlined,
              title: 'Rate App',
              subtitle: 'Share your feedback on the store',
              onTap: _rateApp,
            ),

            _buildProfileTile(
              icon: Icons.privacy_tip_outlined,
              title: 'Privacy Policy',
              subtitle: 'Read our terms and guidelines',
              onTap: _openPrivacyPolicy,
            ),

            const SizedBox(height: 20),

            // Logout Button
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF131C2E),
                  side: const BorderSide(color: Color(0xFF00E5FF)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)),
                ),
                onPressed: widget.onLogout,
                icon: const Icon(Icons.logout, color: Color(0xFF00E5FF)),
                label: const Text('Logout', style: TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.bold)),
              ),
            ),

            const SizedBox(height: 12),

            // Delete Account Permanently
            SizedBox(
              width: double.infinity,
              height: 50,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: Colors.redAccent,
                ),
                onPressed: _confirmDeleteAccount,
                icon: const Icon(Icons.delete_forever),
                label: const Text('Delete Account Permanently', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),

            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  // --- WIDGET BUILDER: HERO DRIVING PERSONA CARD ---
  Widget _buildDrivingPersonaHeroCard(DrivingPersona persona, EcoSafetyReport? report) {
    final Color pColor = persona.primaryColor;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            pColor.withValues(alpha: 0.18),
            const Color(0xFF101726),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: pColor.withValues(alpha: 0.35),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: pColor.withValues(alpha: 0.15),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_isLoadingReport) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                minHeight: 2,
                backgroundColor: Colors.transparent,
                valueColor: AlwaysStoppedAnimation<Color>(pColor),
              ),
            ),
            const SizedBox(height: 12),
          ],
          // Header Row with Persona Badge & Tier
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [pColor, persona.secondaryColor],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: pColor.withValues(alpha: 0.4),
                      blurRadius: 16,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: Icon(persona.icon, size: 30, color: Colors.black),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            'AI DRIVING PERSONA',
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 9.5,
                              letterSpacing: 0.8,
                              fontWeight: FontWeight.w800,
                              color: pColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: pColor.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: pColor.withValues(alpha: 0.5)),
                          ),
                          child: Text(
                            persona.ecoTier,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                              color: pColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      persona.name,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      persona.tagline,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.grey,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // AI Diagnosis Quote Box
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.auto_awesome, size: 16, color: pColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    persona.description,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // AI Personalized Coaching Tip
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: pColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: pColor.withValues(alpha: 0.25)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.lightbulb_outline_rounded, size: 16, color: Colors.amberAccent),
                const SizedBox(width: 10),
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      text: 'AI Coaching Tip: ',
                      style: const TextStyle(
                        color: Colors.amberAccent,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                      children: [
                        TextSpan(
                          text: persona.aiRecommendation,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.normal,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Demo Persona Switcher Ribbon
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              const Text(
                'Preview Persona:',
                style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  _buildPersonaChip('Auto', null),
                  _buildPersonaChip('Eco', DrivingPersonaType.ecoCruiser),
                  _buildPersonaChip('City', DrivingPersonaType.cityCommuter),
                  _buildPersonaChip('Sprint', DrivingPersonaType.aggressiveAccelerator),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPersonaChip(String label, DrivingPersonaType? type) {
    final bool isSelected = _previewOverrideType == type;
    return GestureDetector(
      onTap: () => _setPersonaPreview(type),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF00E5FF) : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? const Color(0xFF00E5FF) : Colors.white24,
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: isSelected ? Colors.black : Colors.white70,
          ),
        ),
      ),
    );
  }

  // --- WIDGET BUILDER: ECO SAFETY SCORE & PLANET SAVINGS ---
  Widget _buildEcoSafetyDashboard(EcoSafetyReport? report) {
    final int score = report?.overallEcoScore ?? 0;
    final double co2 = report?.co2SavedKg ?? 0.0;
    final double fuel = report?.fuelSavedLiters ?? 0.0;
    final int streak = report?.currentStreak ?? 0;
    final double trees = report?.treesPlantedEquivalent ?? 0.0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF101726),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Eco Safety Score',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Based on ${report?.tripsAnalyzed ?? 0} trips telemetry',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
              // Circular Score Badge
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: score >= 85
                        ? const Color(0xFF00E676)
                        : (score >= 70 ? const Color(0xFF00E5FF) : Colors.orangeAccent),
                    width: 3,
                  ),
                  color: Colors.black26,
                ),
                child: Center(
                  child: Text(
                    '$score',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: score >= 85
                          ? const Color(0xFF00E676)
                          : (score >= 70 ? const Color(0xFF00E5FF) : Colors.orangeAccent),
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // 3 Gamified KPI Cards: CO2, Fuel, Smooth Streak
          Row(
            children: [
              // CO2 Saved Card
              Expanded(
                child: _buildMetricTile(
                  icon: Icons.forest_rounded,
                  iconColor: const Color(0xFF00E676),
                  value: '${co2.toStringAsFixed(1)} kg',
                  label: 'CO₂ Prevented',
                  subtext: '≈ $trees Trees 🌲',
                ),
              ),
              const SizedBox(width: 10),

              // Fuel Saved Card
              Expanded(
                child: _buildMetricTile(
                  icon: Icons.local_gas_station_rounded,
                  iconColor: const Color(0xFF00E5FF),
                  value: '${fuel.toStringAsFixed(2)} L',
                  label: 'Fuel Saved',
                  subtext: 'Eco conserved',
                ),
              ),
              const SizedBox(width: 10),

              // Smooth Streak Card
              Expanded(
                child: _buildMetricTile(
                  icon: Icons.local_fire_department_rounded,
                  iconColor: const Color(0xFFFF9100),
                  value: '$streak Trips',
                  label: 'Smooth Streak',
                  subtext: streak >= 3 ? '🔥 1.5x XP Boost' : 'Safe driving',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricTile({
    required IconData icon,
    required Color iconColor,
    required String value,
    required String label,
    required String subtext,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF161F33),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: iconColor.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: iconColor, size: 20),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(fontSize: 10, color: Colors.grey),
          ),
          const SizedBox(height: 3),
          Text(
            subtext,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.bold,
              color: iconColor,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  // --- WIDGET BUILDER: TELEMETRY HABIT RADAR CARD ---
  Widget _buildTelemetryRadarCard(EcoSafetyReport? report) {
    final int accel = report?.accelerationScore ?? 0;
    final int brake = report?.brakingScore ?? 0;
    final int turn = report?.corneringScore ?? 0;
    final int speed = report?.speedScore ?? 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF101726),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Telemetry Driving Habits',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
          ),
          const SizedBox(height: 2),
          const Text(
            'Aggregated sensors from DrivingScoreEngine',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 14),

          _buildHabitRow('Smooth Acceleration', accel, Icons.speed_rounded, const Color(0xFF00E676)),
          const SizedBox(height: 10),
          _buildHabitRow('Anticipatory Braking', brake, Icons.album_rounded, const Color(0xFF00E5FF)),
          const SizedBox(height: 10),
          _buildHabitRow('Cornering Balance', turn, Icons.turn_sharp_right_rounded, const Color(0xFFE040FB)),
          const SizedBox(height: 10),
          _buildHabitRow('Speed Limit Compliance', speed, Icons.timelapse_rounded, const Color(0xFFFFD54F)),
        ],
      ),
    );
  }

  Widget _buildHabitRow(String label, int value, IconData icon, Color color) {
    return Column(
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 8),
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
            const Spacer(),
            Text(
              '$value%',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (value / 100.0).clamp(0.0, 1.0),
            minHeight: 5,
            backgroundColor: Colors.white10,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }

  // --- WIDGET BUILDER: VISUAL SAFETY BADGES ---
  Widget _buildSafetyBadgesSection(EcoSafetyReport? report) {
    final badges = report?.allBadges ?? [];
    final unlockedCount = report?.unlockedBadgeCount ?? 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF101726),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Visual Safety Badges',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF00E5FF).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.3)),
                ),
                child: Text(
                  '$unlockedCount / ${badges.length} Unlocked',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF00E5FF),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Tap any badge to view unlocking criteria and rewards',
            style: TextStyle(fontSize: 11, color: Colors.grey),
          ),
          const SizedBox(height: 14),

          // Horizontal Badges Ribbon
          SizedBox(
            height: 100,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: badges.length,
              separatorBuilder: (context, index) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final badge = badges[index];
                return GestureDetector(
                  onTap: () => _showBadgeDetails(badge),
                  child: Container(
                    width: 82,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    decoration: BoxDecoration(
                      color: badge.isUnlocked
                          ? badge.color.withValues(alpha: 0.12)
                          : const Color(0xFF161F33),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: badge.isUnlocked
                            ? badge.color.withValues(alpha: 0.5)
                            : Colors.white12,
                        width: badge.isUnlocked ? 1.5 : 1.0,
                      ),
                      boxShadow: badge.isUnlocked
                          ? [
                              BoxShadow(
                                color: badge.color.withValues(alpha: 0.2),
                                blurRadius: 10,
                                spreadRadius: 1,
                              ),
                            ]
                          : null,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          badge.icon,
                          color: badge.isUnlocked ? badge.color : Colors.grey,
                          size: 26,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          badge.title,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: badge.isUnlocked ? Colors.white : Colors.grey,
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        if (badge.isUnlocked)
                          const Text(
                            'UNLOCKED',
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF00E676),
                            ),
                          )
                        else
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: badge.progress,
                              backgroundColor: Colors.white10,
                              valueColor: AlwaysStoppedAnimation<Color>(badge.color.withValues(alpha: 0.6)),
                              minHeight: 3,
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF101726),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: ListTile(
        leading: Icon(icon, color: const Color(0xFF00E5FF)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: Colors.grey),
        onTap: onTap,
      ),
    );
  }
}

class _UnlockedEncryptedPdfScreen extends StatelessWidget {
  final Uint8List previewPdfBytes;
  final String encryptedPdfUriOrPath;
  final String displayPath;

  const _UnlockedEncryptedPdfScreen({
    required this.previewPdfBytes,
    required this.encryptedPdfUriOrPath,
    required this.displayPath,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF060B18),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B132B),
        title: const Text(
          'Driving Backup PDF (Unlocked)',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: 'Open in External PDF App',
            icon: const Icon(Icons.open_in_new_rounded, color: Color(0xFF00E5FF)),
            onPressed: () async {
              final opened = await StorageLocationService.openPdfExternally(
                encryptedPdfUriOrPath,
              );
              if (!opened && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('No external PDF viewer app found on device.'),
                  ),
                );
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: const Color(0xFF101726),
            child: Text(
              'Saved file: $displayPath',
              style: const TextStyle(color: Color(0xFF00E676), fontSize: 11),
            ),
          ),
          Expanded(
            child: PdfPreview(
              build: (format) async => previewPdfBytes,
              pdfFileName: 'DriveIQ_Driving_Backup.pdf',
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
            ),
          ),
        ],
      ),
    );
  }
}