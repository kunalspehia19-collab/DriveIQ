import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:another_telephony/telephony.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/voice_assistant_service.dart';
import '../services/media_control_service.dart';
import '../services/tts_service.dart';
import '../services/waypoint_service.dart';

class VoiceAssistantScreen extends StatefulWidget {
  final Function(int) onNavigateToTab;

  const VoiceAssistantScreen({super.key, required this.onNavigateToTab});

  @override
  State<VoiceAssistantScreen> createState() => _VoiceAssistantScreenState();
}

class _VoiceAssistantScreenState extends State<VoiceAssistantScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final VoiceAssistantService _assistantService = VoiceAssistantService.instance;

  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  bool _hasNotificationAccess = true;
  Map<String, dynamic> _trackInfo = {'hasActiveSession': false, 'isPlaying': false};
  Timer? _trackPollTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.95, end: 1.15).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _assistantService.addListener(_onAssistantUpdate);

    _checkNotificationAccess();
    _fetchCurrentTrack();

    _trackPollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (mounted) _fetchCurrentTrack();
    });
  }

  void _onAssistantUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _assistantService.removeListener(_onAssistantUpdate);
    _assistantService.cancel();
    _pulseController.dispose();
    _trackPollTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkNotificationAccess();
      _fetchCurrentTrack();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      _assistantService.cancel();
    }
  }

  Future<void> _checkNotificationAccess() async {
    final granted = await MediaControlService.isNotificationAccessGranted();
    if (mounted) {
      setState(() {
        _hasNotificationAccess = granted;
      });
    }
  }

  Future<void> _fetchCurrentTrack() async {
    final info = await MediaControlService.getCurrentTrackInfo();
    if (mounted) {
      setState(() {
        _trackInfo = info;
      });
    }
  }

  void _onOrbTapped() {
    if (_assistantService.state == AssistantState.commandListening ||
        _assistantService.state == AssistantState.prompting) {
      _assistantService.cancel();
    } else {
      _assistantService.triggerAssistantFlow();
    }
  }

  Future<void> _executeQuickChip(String command) async {
    await _assistantService.runTextCommand(command);
  }

  Future<void> _handleInAppNavigateHome() async {
    await _assistantService.runTextCommand('navigate to Home');
    if (_assistantService.delegateSetWaypointAndOpenMap == null) {
      widget.onNavigateToTab(0);
    }
  }

  Future<void> _handleInAppNearestPetrolPump() async {
    await _assistantService.runTextCommand('find nearest petrol pump');
    if (_assistantService.delegateSetWaypointAndOpenMap == null) {
      widget.onNavigateToTab(0);
    }
  }

  void _showSetHomeDialog(BuildContext context) {
    _assistantService.cancel();
    final addressController = TextEditingController();
    String? errorMsg;
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF0F172A),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: const Color(0xFF00E5FF).withValues(alpha: 0.4),
                  width: 1.5,
                ),
              ),
              title: const Row(
                children: [
                  Icon(Icons.home_rounded, color: Color(0xFF00E5FF), size: 24),
                  SizedBox(width: 10),
                  Text(
                    "Set Home Location",
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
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
                      "Save your real Home GPS coordinate so DriveIQ knows when you are at Home and calculates exact distance when away.",
                      style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12, height: 1.4),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF00E5FF),
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.my_location_rounded, size: 18),
                        label: const Text(
                          "Use My Current Location as Home",
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        onPressed: isSaving
                            ? null
                            : () async {
                                setDialogState(() {
                                  isSaving = true;
                                  errorMsg = null;
                                });
                                Position? pos =
                                    _assistantService.delegateGetCurrentPosition?.call();
                                try {
                                  pos ??= await Geolocator.getCurrentPosition(
                                    locationSettings: const LocationSettings(
                                      accuracy: LocationAccuracy.high,
                                      timeLimit: Duration(seconds: 5),
                                    ),
                                  );
                                } catch (_) {}
                                try {
                                  pos ??= await Geolocator.getLastKnownPosition();
                                } catch (_) {}

                                if (pos == null) {
                                  if (dialogCtx.mounted) {
                                    setDialogState(() {
                                      isSaving = false;
                                      errorMsg =
                                          "Could not detect GPS location. Enable Location/GPS and try again.";
                                    });
                                  }
                                  return;
                                }

                                await WaypointService.setHomeCoordinates(
                                  pos.latitude,
                                  pos.longitude,
                                  currentPos: pos,
                                );
                                _assistantService.recordActionResult(
                                  const AssistantActionResult(
                                    command: "set home here",
                                    spokenReply:
                                        "Saved your current GPS location as Home.",
                                    displayTitle: "Home Location Saved",
                                    displaySubtitle:
                                        "Current location set as Home (0 m away)",
                                    icon: Icons.home_rounded,
                                    color: Color(0xFF00E676),
                                  ),
                                  spokenInput: "Set current location as Home",
                                );

                                if (dialogCtx.mounted && Navigator.of(dialogCtx).canPop()) {
                                  Navigator.of(dialogCtx).pop();
                                }
                                await TTSService.speak(
                                  "Saved your current location as Home.",
                                );
                                if (mounted) {
                                  ScaffoldMessenger.of(this.context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        "Home saved at your current GPS location!",
                                      ),
                                    ),
                                  );
                                }
                              },
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      "Or search your Home address:",
                      style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: addressController,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: "e.g. Sector 17, Chandigarh",
                        hintStyle: const TextStyle(color: Color(0xFF64748B)),
                        filled: true,
                        fillColor: const Color(0xFF1E293B),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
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
                    if (isSaving) ...[
                      const SizedBox(height: 12),
                      const Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            color: Color(0xFF00E5FF),
                            strokeWidth: 2,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.of(dialogCtx).pop(),
                  child: const Text("Cancel", style: TextStyle(color: Color(0xFF94A3B8))),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2979FF),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: isSaving
                      ? null
                      : () async {
                          final query = addressController.text.trim();
                          if (query.isEmpty) {
                            setDialogState(
                              () => errorMsg = "Enter an address or tap Use My Current Location.",
                            );
                            return;
                          }
                          setDialogState(() {
                            isSaving = true;
                            errorMsg = null;
                          });
                          final pos = _assistantService.delegateGetCurrentPosition?.call();
                          final wp = await WaypointService.searchAndSetHomeAddress(
                            query,
                            currentPos: pos,
                          );
                          if (!dialogCtx.mounted) return;
                          if (wp == null) {
                            setDialogState(() {
                              isSaving = false;
                              errorMsg =
                                  "Address not found. Try a more specific landmark/city or use current location.";
                            });
                            return;
                          }
                          final distLabel = WaypointService.formatDistance(wp.distanceKm);
                          _assistantService.recordActionResult(
                            AssistantActionResult(
                              command: "set home to $query",
                              spokenReply: "Home location updated to $query.",
                              displayTitle: "Home Location Saved",
                              displaySubtitle: "$query • $distLabel away",
                              icon: Icons.home_rounded,
                              color: const Color(0xFF00E676),
                            ),
                            spokenInput: "Set Home to $query",
                          );
                          Navigator.of(dialogCtx).pop();
                          await TTSService.speak("Home location saved.");
                        },
                  child: const Text("Save Address"),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 300), addressController.dispose);
    });
  }

  void _showSendSmsDialog(BuildContext context) {
    _assistantService.cancel();
    final TextEditingController nameController = TextEditingController();
    final TextEditingController messageController = TextEditingController();
    String? errorMessage;
    bool isSending = false;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF0F172A),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: const Color(0xFF00E5FF).withValues(alpha: 0.4),
                  width: 1.5,
                ),
              ),
              title: const Row(
                children: [
                  Icon(Icons.sms_rounded, color: Color(0xFF00E5FF), size: 24),
                  SizedBox(width: 10),
                  Text(
                    "Send SMS",
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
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
                      "To whom do you want to send? (Enter contact name)",
                      style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: nameController,
                      autofocus: true,
                      textInputAction: TextInputAction.next,
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: "e.g. Kunal, Mom, Rahul",
                        hintStyle: const TextStyle(color: Color(0xFF64748B)),
                        prefixIcon: const Icon(
                          Icons.person_search_rounded,
                          color: Color(0xFF00E5FF),
                        ),
                        filled: true,
                        fillColor: const Color(0xFF1E293B),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: const Color(0xFF00E5FF).withValues(alpha: 0.3),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: Color(0xFF00E5FF),
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      "What is the message?",
                      style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: messageController,
                      maxLines: 3,
                      minLines: 2,
                      textInputAction: TextInputAction.done,
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: "Type your SMS message...",
                        hintStyle: const TextStyle(color: Color(0xFF64748B)),
                        prefixIcon: const Padding(
                          padding: EdgeInsets.only(bottom: 24),
                          child: Icon(
                            Icons.message_rounded,
                            color: Color(0xFF00E5FF),
                          ),
                        ),
                        filled: true,
                        fillColor: const Color(0xFF1E293B),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: const Color(0xFF00E5FF).withValues(alpha: 0.3),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: Color(0xFF00E5FF),
                            width: 2,
                          ),
                        ),
                      ),
                      onSubmitted: (_) {
                        if (!isSending) {
                          _performSmsContactCheck(
                            nameController,
                            messageController,
                            dialogCtx,
                            (msg) => setDialogState(() => errorMessage = msg),
                            (loading) => setDialogState(() => isSending = loading),
                          );
                        }
                      },
                    ),
                    if (errorMessage != null) ...[
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: Color(0xFFFF5252),
                            size: 16,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              errorMessage!,
                              style: const TextStyle(
                                color: Color(0xFFFF5252),
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (isSending) ...[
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
              ),
              actions: [
                TextButton(
                  onPressed: isSending ? null : () => Navigator.of(dialogCtx).pop(),
                  child: const Text("Cancel", style: TextStyle(color: Color(0xFF94A3B8))),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00E5FF),
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.send_rounded, size: 18),
                  label: const Text("Send SMS", style: TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: isSending
                      ? null
                      : () => _performSmsContactCheck(
                            nameController,
                            messageController,
                            dialogCtx,
                            (msg) => setDialogState(() => errorMessage = msg),
                            (loading) => setDialogState(() => isSending = loading),
                          ),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 300), () {
        nameController.dispose();
        messageController.dispose();
      });
    });
  }

  Future<void> _performSmsContactCheck(
    TextEditingController nameController,
    TextEditingController messageController,
    BuildContext dialogCtx,
    Function(String?) setError,
    Function(bool) setLoading,
  ) async {
    final query = nameController.text.trim();
    final messageText = messageController.text.trim();

    if (query.isEmpty) {
      setError("Please enter a contact name.");
      return;
    }
    if (messageText.isEmpty) {
      setError("Please enter the message you want to send.");
      return;
    }

    setLoading(true);
    setError(null);

    try {
      final hasContactsPerm = await FlutterContacts.requestPermission(readonly: true);
      if (!hasContactsPerm) {
        setError("Contacts permission is denied. Please allow contacts permission.");
        return;
      }

      final contacts = await FlutterContacts.getContacts(withProperties: true);
      final Contact? match = VoiceAssistantService.findBestContactMatch(contacts, query);

      if (match == null) {
        setError("Contact '$query' does not exist in your phone contacts.");
        return;
      }

      if (match.phones.isEmpty) {
        setError("Contact '${match.displayName}' exists, but has no phone number saved.");
        return;
      }

      final phone = match.phones.first.number;
      final cleanDigits = phone.replaceAll(RegExp(r'[^\d+]'), '');
      if (cleanDigits.isEmpty) {
        setError("Contact '${match.displayName}' does not have a valid phone number.");
        return;
      }

      // Request SMS permission and send automatically via phone SMS service
      bool sentDirectly = false;
      try {
        final smsPermission = await Permission.sms.request();
        if (smsPermission.isGranted) {
          await Telephony.instance.sendSms(
            to: cleanDigits,
            message: messageText,
          );
          sentDirectly = true;
        }
      } catch (e) {
        debugPrint("Direct SMS send failed, falling back to SMS app: $e");
      }

      if (!sentDirectly) {
        final encodedBody = Uri.encodeComponent(messageText);
        final uri = Uri.parse('sms:$cleanDigits?body=$encodedBody');
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } else {
          await launchUrl(
            Uri.parse('smsto:$cleanDigits?body=$encodedBody'),
            mode: LaunchMode.externalApplication,
          );
        }
      }

      if (dialogCtx.mounted && Navigator.of(dialogCtx).canPop()) {
        Navigator.of(dialogCtx).pop();
      }

      final spoken = sentDirectly
          ? "SMS sent to ${match.displayName}."
          : "Opening SMS app to send your message to ${match.displayName}.";

      _assistantService.recordActionResult(
        AssistantActionResult(
          command: "send sms to ${match.displayName}",
          spokenReply: spoken,
          displayTitle: sentDirectly
              ? "SMS Sent to ${match.displayName}"
              : "SMS Ready for ${match.displayName}",
          displaySubtitle: "$phone • \"$messageText\"",
          icon: Icons.sms_rounded,
          color: sentDirectly ? const Color(0xFF00E676) : const Color(0xFF00E5FF),
        ),
        spokenInput: "Send SMS to ${match.displayName}: $messageText",
      );

      await TTSService.speak(spoken);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              sentDirectly
                  ? "SMS sent to ${match.displayName} ($phone)"
                  : "Opened SMS app for ${match.displayName} ($phone)",
            ),
            backgroundColor: const Color(0xFF0F172A),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      setError("Error sending SMS: $e");
    } finally {
      if (dialogCtx.mounted) {
        setLoading(false);
      }
    }
  }

  Future<void> _executeMediaAction(String action) async {
    switch (action) {
      case 'pause':
        await MediaControlService.pauseMedia(speakFeedback: true);
        break;
      case 'play':
        await MediaControlService.playMedia(speakFeedback: true);
        break;
      case 'next':
        await MediaControlService.nextTrack(speakFeedback: true);
        break;
      case 'previous':
        await MediaControlService.previousTrack(speakFeedback: true);
        break;
      case 'youtube_music':
        final uri = Uri.parse('https://music.youtube.com');
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
        break;
      case 'spotify':
        final uri = Uri.parse('spotify://');
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
        break;
    }
    await Future.delayed(const Duration(milliseconds: 400));
    _fetchCurrentTrack();
  }

  @override
  Widget build(BuildContext context) {
    final hasActive = _trackInfo['hasActiveSession'] == true;
    final trackTitle = _trackInfo['title'] ?? 'No Media Playing';
    final trackArtist = _trackInfo['artist'] ?? '';
    final packageName = _trackInfo['packageName'] ?? '';

    final state = _assistantService.state;
    final isListening = state == AssistantState.commandListening;
    final isPrompting = state == AssistantState.prompting;
    final isWakeWordListening = state == AssistantState.wakeWordListening;
    final isExecuting = state == AssistantState.executing;
    final isSpeakingReply = state == AssistantState.speakingReply;

    String statusText;
    Color statusColor;
    if (isPrompting) {
      statusText = "DriveIQ: What can I do for you?";
      statusColor = const Color(0xFF00E5FF);
    } else if (isListening) {
      statusText = "Listening... Speak your command";
      statusColor = const Color(0xFFFF5252);
    } else if (isExecuting) {
      statusText = "Processing request...";
      statusColor = const Color(0xFFE040FB);
    } else if (isSpeakingReply) {
      statusText = "DriveIQ Vocalizing...";
      statusColor = const Color(0xFF00E676);
    } else if (isWakeWordListening) {
      statusText = "Listening for 'Hi DriveIQ' • Tap to Speak";
      statusColor = const Color(0xFF82B1FF);
    } else {
      statusText = "Tap Orb or 'Speak' to talk";
      statusColor = const Color(0xFF90A4AE);
    }

    return Scaffold(
      backgroundColor: const Color(0xFF060B18),
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "DriveIQ Voice Assistant",
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 18,
                color: Colors.white,
              ),
            ),
            Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: statusColor.withValues(alpha: 0.8),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  _assistantService.isWakeWordEnabled ? "Wake-Word: 'Hi DriveIQ' Active" : "Tap Orb or 'Speak' to Talk",
                  style: TextStyle(fontSize: 11, color: statusColor),
                ),
              ],
            ),
          ],
        ),
        backgroundColor: const Color(0xFF0B132B),
        elevation: 0,
        actions: [
          // Ambient Wake-Word Toggle Switch
          IconButton(
            icon: Icon(
              _assistantService.isWakeWordEnabled
                  ? Icons.record_voice_over_rounded
                  : Icons.voice_over_off_rounded,
              color: _assistantService.isWakeWordEnabled
                  ? const Color(0xFF00E5FF)
                  : const Color(0xFF64748B),
            ),
            tooltip: _assistantService.isWakeWordEnabled
                ? "Wake-word 'Hi DriveIQ' enabled"
                : "Wake-word 'Hi DriveIQ' disabled",
            onPressed: () {
              final next = !_assistantService.isWakeWordEnabled;
              _assistantService.setWakeWordEnabled(next);
            },
          ),
          IconButton(
            icon: const Icon(Icons.settings, color: Colors.white70),
            tooltip: "Media Permissions",
            onPressed: () => MediaControlService.openNotificationAccessSettings(),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
        child: Column(
          children: [
            // 1. Notification Access Alert (if disabled)
            if (!_hasNotificationAccess) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF261E05),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFFB300).withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: Color(0xFFFFB300), size: 26),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          Text(
                            "Media Control Access Required",
                            style: TextStyle(
                              color: Color(0xFFFFB300),
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            "Enable DriveIQ in Notification Access to control music hands-free.",
                            style: TextStyle(color: Color(0xFFFFD54F), fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFFB300),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                      ),
                      onPressed: () => MediaControlService.openNotificationAccessSettings(),
                      child: const Text("Enable", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ),
            ],

            // 2. Center Animated AI Glowing Voice Orb
            const SizedBox(height: 10),
            Center(
              child: GestureDetector(
                onTap: _onOrbTapped,
                child: AnimatedBuilder(
                  animation: _pulseAnimation,
                  builder: (context, child) {
                    final scale = (isListening || isPrompting || isSpeakingReply)
                        ? _pulseAnimation.value
                        : 1.0;

                    return Transform.scale(
                      scale: scale,
                      child: Container(
                        width: 140,
                        height: 140,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: isListening
                                ? const [
                                    Color(0xFFFF5252),
                                    Color(0xFFFF1744),
                                    Color(0xFF7B1FA2),
                                  ]
                                : isPrompting
                                    ? const [
                                        Color(0xFF00E5FF),
                                        Color(0xFF00B0FF),
                                        Color(0xFF651FFF),
                                      ]
                                    : const [
                                        Color(0xFF00E5FF),
                                        Color(0xFF2979FF),
                                        Color(0xFF7B2CBF),
                                      ],
                          ),
                          border: Border.all(
                            color: isListening
                                ? const Color(0xFFFF5252).withValues(alpha: 0.8)
                                : const Color(0xFF00E5FF).withValues(alpha: 0.8),
                            width: 3,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: (isListening ? const Color(0xFFFF5252) : const Color(0xFF00E5FF))
                                  .withValues(alpha: isListening || isPrompting ? 0.6 : 0.35),
                              blurRadius: isListening ? 36 : 24,
                              spreadRadius: isListening ? 8 : 2,
                            ),
                            BoxShadow(
                              color: const Color(0xFF7B2CBF).withValues(alpha: 0.4),
                              blurRadius: 40,
                            ),
                          ],
                        ),
                        child: Center(
                          child: Icon(
                            isListening
                                ? Icons.mic_rounded
                                : isPrompting
                                    ? Icons.graphic_eq_rounded
                                    : isSpeakingReply
                                        ? Icons.volume_up_rounded
                                        : Icons.mic_none_rounded,
                            size: 54,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Assistant Status Pill
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: statusColor.withValues(alpha: 0.35)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isListening
                        ? Icons.hearing_rounded
                        : isPrompting
                            ? Icons.record_voice_over_rounded
                            : Icons.auto_awesome_rounded,
                    size: 16,
                    color: statusColor,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      statusText,
                      style: TextStyle(
                        color: statusColor,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // 3. Spoken Text & Action Card HUD
            _buildTranscriptAndResultHud(),

            const SizedBox(height: 20),

            // 4. Quick Google Assistant Action Suggestion Chips
            _buildQuickActionChips(),

            const SizedBox(height: 24),

            // 5. Active Media Card & Media Controls
            _buildMediaControlCard(hasActive, trackTitle, trackArtist, packageName),
          ],
        ),
      ),
    );
  }

  Widget _buildTranscriptAndResultHud() {
    final spoken = _assistantService.currentSpokenText;
    final lastResult = _assistantService.lastResult;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFF00E5FF).withValues(alpha: 0.25),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: const [
              Icon(Icons.chat_bubble_outline_rounded, color: Color(0xFF00E5FF), size: 18),
              SizedBox(width: 8),
              Text(
                "Conversation & Task Response",
                style: TextStyle(
                  color: Color(0xFF94A3B8),
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // User spoken query bubble
          if (spoken.isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("You: ", style: TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.bold)),
                  Expanded(
                    child: Text(
                      spoken,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],

          // Assistant Last Result / Execution Card
          if (lastResult != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: lastResult.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: lastResult.color.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: lastResult.color.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(lastResult.icon, color: lastResult.color, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          lastResult.displayTitle ?? "DriveIQ Assistant",
                          style: TextStyle(
                            color: lastResult.color,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        if (lastResult.displaySubtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            lastResult.displaySubtitle!,
                            style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12),
                          ),
                        ],
                        const SizedBox(height: 4),
                        Text(
                          lastResult.spokenReply,
                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11, fontStyle: FontStyle.italic),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ] else if (spoken.isEmpty) ...[
            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 8.0),
                child: Text(
                  "Say 'Hi DriveIQ' to ask for navigation, calls, music, or trips.",
                  style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQuickActionChips() {
    final actions = [
      {'label': '📍 Navigate Home', 'cmd': 'navigate to Home'},
      {'label': '🏠 Set Home', 'cmd': 'set_home_dialog'},
      {'label': '⛽ Nearest Petrol Pump', 'cmd': 'find nearest petrol pump'},
      {'label': '📞 Phone Call', 'cmd': 'call'},
      {'label': '💬 Send SMS', 'cmd': 'send message'},
      {'label': '🎵 Play Music', 'cmd': 'play music'},
      {'label': '🚗 Start Trip', 'cmd': 'start trip'},
      {'label': '🪞 Windshield HUD', 'cmd': 'open hud'},
      {'label': '🗺️ Route Map', 'cmd': 'open route map'},
      {'label': '⏰ What time is it?', 'cmd': 'what time is it'},
      {'label': '🌤️ Weather', 'cmd': 'what is the weather'},
      {'label': '😂 Tell me a joke', 'cmd': 'tell me a joke'},
      {'label': '⚡ My Speed', 'cmd': 'what is my speed'},
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Align(
          alignment: Alignment.centerLeft,
          child: Text(
            "Google Assistant Capabilities (Tap or Speak):",
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: Color(0xFF94A3B8),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: actions.map((act) {
            return InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () {
                if (act['cmd'] == 'navigate to Home') {
                  _handleInAppNavigateHome();
                } else if (act['cmd'] == 'set_home_dialog') {
                  _showSetHomeDialog(context);
                } else if (act['cmd'] == 'find nearest petrol pump') {
                  _handleInAppNearestPetrolPump();
                } else if (act['cmd'] == 'send message') {
                  _showSendSmsDialog(context);
                } else {
                  _executeQuickChip(act['cmd']!);
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.2)),
                ),
                child: Text(
                  act['label']!,
                  style: const TextStyle(
                    color: Color(0xFFE2E8F0),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildMediaControlCard(
    bool hasActive,
    String trackTitle,
    String trackArtist,
    String packageName,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: hasActive ? const Color(0xFF00E5FF).withValues(alpha: 0.3) : const Color(0xFF1E293B),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 8,
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF00E5FF).withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.music_note_rounded, color: Color(0xFF00E5FF), size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trackTitle,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: Colors.white,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      trackArtist.isNotEmpty
                          ? trackArtist
                          : (packageName.isNotEmpty ? packageName : "YouTube Music / Spotify / Media"),
                      style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, color: Color(0xFF64748B), size: 20),
                tooltip: "Refresh Media",
                onPressed: _fetchCurrentTrack,
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Playback buttons
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildControlButton(
                icon: Icons.skip_previous_rounded,
                tooltip: "Previous Track",
                color: Colors.white70,
                onTap: () => _executeMediaAction('previous'),
              ),
              _buildControlButton(
                icon: Icons.pause_rounded,
                tooltip: "Pause Track",
                color: const Color(0xFFFF5252),
                isLarge: true,
                onTap: () => _executeMediaAction('pause'),
              ),
              _buildControlButton(
                icon: Icons.play_arrow_rounded,
                tooltip: "Play / Resume",
                color: const Color(0xFF00E5FF),
                isLarge: true,
                onTap: () => _executeMediaAction('play'),
              ),
              _buildControlButton(
                icon: Icons.skip_next_rounded,
                tooltip: "Next Track",
                color: Colors.white70,
                onTap: () => _executeMediaAction('next'),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // External Launchers
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.music_video_rounded, color: Color(0xFFFF0000), size: 18),
                label: const Text("YouTube Music", style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12)),
                onPressed: () => _executeMediaAction('youtube_music'),
              ),
              const SizedBox(width: 16),
              TextButton.icon(
                icon: const Icon(Icons.open_in_new_rounded, color: Color(0xFF1DB954), size: 18),
                label: const Text("Spotify", style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12)),
                onPressed: () => _executeMediaAction('spotify'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildControlButton({
    required IconData icon,
    required String tooltip,
    required Color color,
    required VoidCallback onTap,
    bool isLarge = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(30),
          onTap: onTap,
          child: Container(
            padding: EdgeInsets.all(isLarge ? 12 : 10),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.15),
              border: Border.all(color: color.withValues(alpha: 0.4)),
            ),
            child: Icon(icon, color: color, size: isLarge ? 28 : 22),
          ),
        ),
      ),
    );
  }
}
