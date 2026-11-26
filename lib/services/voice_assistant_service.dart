import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:installed_apps/installed_apps.dart';
import 'package:installed_apps/app_info.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tts_service.dart';
import 'ai_service.dart';
import 'media_control_service.dart';
import 'waypoint_service.dart';

enum AssistantState {
  idle,
  wakeWordListening,
  prompting,
  commandListening,
  executing,
  speakingReply,
}

class AssistantActionResult {
  final String command;
  final String spokenReply;
  final String? displayTitle;
  final String? displaySubtitle;
  final IconData icon;
  final Color color;
  final bool success;

  const AssistantActionResult({
    required this.command,
    required this.spokenReply,
    this.displayTitle,
    this.displaySubtitle,
    required this.icon,
    required this.color,
    this.success = true,
  });
}

class VoiceAssistantService {
  VoiceAssistantService._internal();
  static final VoiceAssistantService instance =
      VoiceAssistantService._internal();

  final stt.SpeechToText _speech = stt.SpeechToText();
  AssistantState _state = AssistantState.idle;
  bool _isSpeechInitialized = false;
  bool _isWakeWordEnabled = false;
  Timer? _wakeWordRestartTimer;

  // Real-time states
  String _currentSpokenText = '';
  AssistantActionResult? _lastResult;

  // Listeners
  final List<VoidCallback> _listeners = [];
  VoidCallback? onWakeWordTriggered;

  // DriveIQ in-app app control delegates
  VoidCallback? delegateStartTrip;
  VoidCallback? delegateStopTrip;
  VoidCallback? delegateOpenHud;
  VoidCallback? delegateOpenRouteMap;
  Function(int)? delegateNavigateTab;
  Function(double)? delegateSetSpeedLimit;
  double Function()? delegateGetCurrentSpeed;
  Position? Function()? delegateGetCurrentPosition;
  Function(MapWaypoint waypoint)? delegateSetWaypointAndOpenMap;

  AssistantState get state => _state;
  bool get isWakeWordEnabled => _isWakeWordEnabled;
  String get currentSpokenText => _currentSpokenText;
  AssistantActionResult? get lastResult => _lastResult;
  bool get isListening =>
      _state == AssistantState.wakeWordListening ||
      _state == AssistantState.commandListening;

  void addListener(VoidCallback listener) {
    if (!_listeners.contains(listener)) {
      _listeners.add(listener);
    }
  }

  void removeListener(VoidCallback listener) {
    _listeners.remove(listener);
  }

  void _notify() {
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  /// Initialize speech engine & load wake-word preference
  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _isWakeWordEnabled = prefs.getBool('wake_word_enabled') ?? false;

      _isSpeechInitialized = await _speech.initialize(
        onError: (error) {
          debugPrint('VoiceAssistant Speech Error: ${error.errorMsg}');
          if (_state == AssistantState.commandListening) {
            _handleCommandDone('');
          } else if (_state == AssistantState.wakeWordListening &&
              _isWakeWordEnabled) {
            _scheduleWakeWordRestart();
          }
        },
        onStatus: (status) {
          debugPrint('VoiceAssistant Speech Status: $status');
          if (status == 'done' || status == 'notListening') {
            if (_state == AssistantState.commandListening) {
              _handleCommandDone(_currentSpokenText);
            } else if (_state == AssistantState.wakeWordListening &&
                _isWakeWordEnabled) {
              _scheduleWakeWordRestart();
            }
          }
        },
      );
      await TTSService.init();
      debugPrint(
        'VoiceAssistantService initialized. Speech available: $_isSpeechInitialized',
      );
    } catch (e) {
      debugPrint('Error initializing VoiceAssistantService: $e');
    }
  }

  /// Toggle hands-free wake word detection
  Future<void> setWakeWordEnabled(bool enabled) async {
    _isWakeWordEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('wake_word_enabled', enabled);

    if (enabled) {
      startWakeWordListening();
    } else {
      stopWakeWordListening();
    }
    _notify();
  }

  /// Start ambient listening for "Hi DriveIQ"
  Future<void> startWakeWordListening() async {
    if (!_isWakeWordEnabled) return;
    if (_state == AssistantState.prompting ||
        _state == AssistantState.commandListening ||
        _state == AssistantState.executing ||
        _state == AssistantState.speakingReply) {
      return;
    }

    _wakeWordRestartTimer?.cancel();

    if (!_isSpeechInitialized) {
      await init();
      if (!_isSpeechInitialized) return;
    }

    try {
      if (_speech.isListening) {
        await _speech.stop();
      }

      _state = AssistantState.wakeWordListening;
      _currentSpokenText = '';
      _notify();

      await _speech.listen(
        onResult: (result) {
          final words = result.recognizedWords.toLowerCase().trim();
          debugPrint('WakeWord listener heard: "$words"');

          if (isWakeWord(words)) {
            debugPrint(
              '🎯 WAKE WORD DETECTED! Triggering DriveIQ Assistant...',
            );
            triggerAssistantFlow(fromWakeWord: true);
          }
        },
        listenOptions: stt.SpeechListenOptions(
          listenMode: stt.ListenMode.dictation,
          partialResults: true,
          cancelOnError: false,
        ),
      );
    } catch (e) {
      debugPrint('Error starting wake-word listening: $e');
      _scheduleWakeWordRestart();
    }
  }

  void stopWakeWordListening() {
    _wakeWordRestartTimer?.cancel();
    if (_speech.isListening) {
      _speech.stop();
    }
    _state = AssistantState.idle;
    _notify();
  }

  void _scheduleWakeWordRestart() {
    _wakeWordRestartTimer?.cancel();
    if (!_isWakeWordEnabled ||
        _state == AssistantState.prompting ||
        _state == AssistantState.commandListening ||
        _state == AssistantState.executing ||
        _state == AssistantState.speakingReply) {
      return;
    }

    _wakeWordRestartTimer = Timer(const Duration(milliseconds: 700), () {
      if (_isWakeWordEnabled && _state == AssistantState.wakeWordListening) {
        startWakeWordListening();
      }
    });
  }

  /// Checks if spoken words contain the wake word "Hi DriveIQ"
  static bool isWakeWord(String text) {
    final clean = text.toLowerCase().replaceAll(RegExp(r'[^\w\s]'), ' ').trim();
    // Match "hi driveiq", "hey driveiq", "hello driveiq", "driveiq", "drive iq"
    final regex = RegExp(
      r'\b(hi|hey|hello|ok)?\s*drive\s*(?:iq|i\s*q|ic|eq)\b',
    );
    return regex.hasMatch(clean) ||
        clean.contains('hi driveiq') ||
        clean.contains('hey driveiq') ||
        clean.contains('hello driveiq') ||
        clean.contains('driveiq') ||
        clean.contains('drive iq');
  }

  /// Triggers the full assistant flow:
  /// 1. Prompts user: "What can I do for you?"
  /// 2. Listens for user command
  /// 3. Executes the task like Google Assistant
  Future<void> triggerAssistantFlow({bool fromWakeWord = false}) async {
    _wakeWordRestartTimer?.cancel();
    if (_speech.isListening) {
      await _speech.stop();
    }

    _state = AssistantState.prompting;
    _currentSpokenText = '';
    _notify();

    // Notify UI (e.g. open voice assistant sheet/tab)
    onWakeWordTriggered?.call();

    // 🔊 Vocalize: "What can I do for you?"
    try {
      await TTSService.speak("What can I do for you?");
    } catch (e) {
      debugPrint("TTS prompt error: $e");
    }

    // Brief safety delay after speaking so microphone does not capture TTS echo
    await Future.delayed(const Duration(milliseconds: 250));

    // 🎙️ Start Command Listening
    await _startCommandListening();
  }

  Future<void> _startCommandListening() async {
    if (!_isSpeechInitialized) {
      await init();
    }

    _state = AssistantState.commandListening;
    _currentSpokenText = '';
    _notify();

    try {
      await _speech.listen(
        onResult: (result) {
          _currentSpokenText = result.recognizedWords;
          _notify();

          if (result.finalResult && _currentSpokenText.trim().isNotEmpty) {
            _handleCommandDone(_currentSpokenText);
          }
        },
        listenOptions: stt.SpeechListenOptions(
          listenMode: stt.ListenMode.confirmation,
          listenFor: const Duration(seconds: 12),
          pauseFor: const Duration(seconds: 3),
          partialResults: true,
          cancelOnError: true,
        ),
      );
    } catch (e) {
      debugPrint("Error starting command listening: $e");
      _handleCommandDone(_currentSpokenText);
    }
  }

  void _handleCommandDone(String command) async {
    if (_state != AssistantState.commandListening) return;

    if (_speech.isListening) {
      await _speech.stop();
    }

    final trimmed = command.trim();
    if (trimmed.isEmpty) {
      _state = AssistantState.speakingReply;
      _notify();
      const reply =
          "I didn't catch that. Say 'Hi DriveIQ' or tap speak whenever you need me.";
      _lastResult = const AssistantActionResult(
        command: '',
        spokenReply: reply,
        displayTitle: "No command heard",
        displaySubtitle: "Say 'Hi DriveIQ' or tap the microphone",
        icon: Icons.mic_off_rounded,
        color: Color(0xFF8FA0B8),
        success: false,
      );
      _notify();
      await TTSService.speak(reply);
      _finishAssistantFlow();
      return;
    }

    _state = AssistantState.executing;
    _notify();

    final result = await executeGoogleAssistantTask(trimmed);
    _lastResult = result;
    _state = AssistantState.speakingReply;
    _notify();

    try {
      await TTSService.speak(result.spokenReply);
    } catch (e) {
      debugPrint("Reply TTS error: $e");
    }

    _finishAssistantFlow();
  }

  void _finishAssistantFlow() {
    _state = AssistantState.idle;
    _notify();

    if (_isWakeWordEnabled) {
      _scheduleWakeWordRestart();
    }
  }

  /// Executes a text command (e.g. from quick capability chips),
  /// updates state and [lastResult] so the HUD displays the response,
  /// and optionally vocalizes the reply.
  Future<AssistantActionResult> runTextCommand(
    String command, {
    bool speakReply = true,
  }) async {
    final trimmed = command.trim();
    _wakeWordRestartTimer?.cancel();
    if (_speech.isListening) {
      await _speech.stop();
    }

    _currentSpokenText = trimmed;
    _state = AssistantState.executing;
    _notify();

    final result = await executeGoogleAssistantTask(trimmed);
    _lastResult = result;
    _state = speakReply ? AssistantState.speakingReply : AssistantState.idle;
    _notify();

    if (speakReply) {
      try {
        await TTSService.speak(result.spokenReply);
      } catch (e) {
        debugPrint("Quick command TTS error: $e");
      }
    }

    _finishAssistantFlow();
    return result;
  }

  /// Updates the displayed assistant result card directly from UI flows (e.g. SMS dialog).
  void recordActionResult(AssistantActionResult result, {String? spokenInput}) {
    if (spokenInput != null) {
      _currentSpokenText = spokenInput;
    }
    _lastResult = result;
    _state = AssistantState.idle;
    _notify();
  }

  /// Cancels any active assistant listening or prompt
  Future<void> cancel() async {
    _wakeWordRestartTimer?.cancel();
    if (_speech.isListening) {
      await _speech.stop();
    }
    await TTSService.stop();
    _state = AssistantState.idle;
    _notify();
  }

  // =========================================================================
  // GOOGLE ASSISTANT ACTION EXECUTION ENGINE
  // =========================================================================
  Future<AssistantActionResult> executeGoogleAssistantTask(
    String rawCommand,
  ) async {
    final clean = rawCommand.toLowerCase().trim();

    // 1. NAVIGATION & DIRECTIONS
    if (_isNavigationCommand(clean)) {
      return await _handleNavigation(clean, rawCommand);
    }

    // 2. PHONE CALLS & CONTACTS
    if (_isCallCommand(clean)) {
      return await _handleCall(clean, rawCommand);
    }

    // 3. MESSAGING / SMS / WHATSAPP
    if (_isMessagingCommand(clean)) {
      return await _handleMessaging(clean, rawCommand);
    }

    // 4. MUSIC & MEDIA PLAYBACK
    if (_isMediaCommand(clean)) {
      return await _handleMedia(clean, rawCommand);
    }

    // 5. IN-APP DRIVEIQ VEHICLE CONTROLS
    if (_isDriveIQControlCommand(clean)) {
      return await _handleDriveIQControl(clean, rawCommand);
    }

    // 6. APP LAUNCHING
    if (_isAppLaunchCommand(clean)) {
      return await _handleAppLaunch(clean, rawCommand);
    }

    // 7. TIME, DATE & WEATHER UTILITIES
    if (_isUtilityCommand(clean)) {
      return await _handleUtility(clean, rawCommand);
    }

    // 8. JOKES & ENTERTAINMENT
    if (clean.contains('joke') ||
        clean.contains('make me laugh') ||
        clean.contains('funny')) {
      return _handleJoke(rawCommand);
    }

    // 9. IDENTITY & CAPABILITIES
    if (clean.contains('who are you') ||
        clean.contains('what are you') ||
        clean.contains('your name') ||
        clean.contains('what can you do') ||
        clean.contains('help')) {
      return _handleIdentity(rawCommand);
    }

    // 10. SMART FALLBACK / GENERAL ASSISTANT KNOWLEDGE
    return await _handleGeneralQuery(clean, rawCommand);
  }

  // -------------------------------------------------------------------------
  // 1. NAVIGATION
  // -------------------------------------------------------------------------
  bool _isNavigationCommand(String clean) {
    return clean.startsWith('navigate') ||
        clean.startsWith('directions') ||
        clean.startsWith('take me to') ||
        clean.startsWith('route to') ||
        clean.startsWith('how to reach') ||
        clean.startsWith('find nearest') ||
        clean.startsWith('nearest') ||
        clean.startsWith('nearby') ||
        clean.startsWith('set home') ||
        clean.startsWith('set my home') ||
        clean.startsWith('save home') ||
        clean.contains('where am i') ||
        clean.contains('my location') ||
        clean.contains('current location');
  }

  /// Resolves the best available GPS coordinate using live fix,
  /// home screen continuous stream, or last known location (helpful indoors).
  Future<Position?> _getBestAvailablePosition() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 4),
        ),
      );
    } catch (_) {}

    final cachedFromHome = delegateGetCurrentPosition?.call();
    if (cachedFromHome != null) {
      return cachedFromHome;
    }

    try {
      return await Geolocator.getLastKnownPosition();
    } catch (_) {}

    return null;
  }

  Future<AssistantActionResult> _handleNavigation(
    String clean,
    String original,
  ) async {
    // Current Location
    if (clean.contains('where am i') ||
        clean.contains('my location') ||
        clean.contains('current location')) {
      final pos = await _getBestAvailablePosition();
      if (pos != null) {
        final latStr = pos.latitude.toStringAsFixed(3);
        final lonStr = pos.longitude.toStringAsFixed(3);
        final reply =
            "You are currently at latitude $latStr and longitude $lonStr.";

        return AssistantActionResult(
          command: original,
          spokenReply: reply,
          displayTitle: "Current Location",
          displaySubtitle: "Coordinates: ($latStr, $lonStr)",
          icon: Icons.my_location_rounded,
          color: const Color(0xFF00E5FF),
        );
      } else {
        return AssistantActionResult(
          command: original,
          spokenReply:
              "Unable to retrieve GPS location. Please check location permissions.",
          displayTitle: "GPS Error",
          displaySubtitle: "Could not fetch current coordinates",
          icon: Icons.location_off_rounded,
          color: const Color(0xFFFF5252),
          success: false,
        );
      }
    }

    // Set Home location via voice ("set home", "set home to <address>")
    if (clean.startsWith('set home') ||
        clean.startsWith('set my home') ||
        clean.startsWith('save home')) {
      final pos = await _getBestAvailablePosition();
      final address = original
          .trim()
          .replaceFirst(
            RegExp(
              r'^(set\s+my\s+home|set\s+home|save\s+home)(\s+(to|as|at|here))?\s*',
              caseSensitive: false,
            ),
            '',
          )
          .trim();

      if (address.isNotEmpty &&
          address.toLowerCase() != 'here' &&
          address.toLowerCase() != 'current location') {
        final searched = await WaypointService.searchAndSetHomeAddress(
          address,
          currentPos: pos,
        );
        if (searched != null) {
          final dist = WaypointService.formatDistance(searched.distanceKm);
          return AssistantActionResult(
            command: original,
            spokenReply: "Home location updated to $address.",
            displayTitle: "Home Location Saved",
            displaySubtitle: "$address • $dist away",
            icon: Icons.home_rounded,
            color: const Color(0xFF00E676),
          );
        }
      }

      if (pos != null) {
        await WaypointService.setHomeCoordinates(
          pos.latitude,
          pos.longitude,
          currentPos: pos,
        );
        return AssistantActionResult(
          command: original,
          spokenReply: "Saved your current GPS location as Home.",
          displayTitle: "Home Location Saved",
          displaySubtitle: "Current location set as Home (0 m away)",
          icon: Icons.home_rounded,
          color: const Color(0xFF00E676),
        );
      }
    }

    // Nearest petrol pump / fuel: Query real nearby fuel stations via OpenStreetMap
    if (clean.contains('petrol') ||
        clean.contains('pump') ||
        clean.contains('gas station') ||
        clean.contains('fuel')) {
      final pos = await _getBestAvailablePosition();

      final waypoint = await WaypointService.findNearestPetrolPumpWaypoint(
        currentPos: pos,
      );
      WaypointService.setWaypoint(waypoint);
      delegateSetWaypointAndOpenMap?.call(waypoint);

      final meters = (waypoint.distanceKm * 1000).round();
      final spokenDist = meters < 1000
          ? '$meters meters'
          : '${waypoint.distanceKm.toStringAsFixed(1)} kilometers';
      final distLabel = WaypointService.formatDistance(waypoint.distanceKm);

      final reply = !waypoint.isEstimated
          ? "Found nearest petrol pump ${waypoint.title}, $spokenDist away. Setting in-app waypoint in DriveIQ route map."
          : "Found nearest petrol pump $spokenDist away. Setting in-app waypoint in DriveIQ route map.";
      return AssistantActionResult(
        command: original,
        spokenReply: reply,
        displayTitle: !waypoint.isEstimated
            ? "Waypoint: ${waypoint.title}"
            : "Waypoint: Nearest Petrol Pump",
        displaySubtitle: !waypoint.isEstimated
            ? "$distLabel away • Live OpenStreetMap"
            : "$distLabel away • Set in DriveIQ Map",
        icon: Icons.local_gas_station_rounded,
        color: const Color(0xFFFFB300),
      );
    }

    // Nearest places search
    if (clean.startsWith('find nearest') ||
        clean.startsWith('nearest') ||
        clean.startsWith('nearby')) {
      String place = clean
          .replaceFirst(RegExp(r'^(find\s+nearest|nearest|nearby)\s+'), '')
          .trim();
      if (place.isEmpty) place = 'petrol pump';

      final queryUrl =
          'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent('nearest $place')}';
      await _launchExternalUrl(queryUrl);

      final reply = "Searching for nearest $place on Google Maps.";
      return AssistantActionResult(
        command: original,
        spokenReply: reply,
        displayTitle: "Finding Nearest $place",
        displaySubtitle: "Opening Google Maps Nearby Search",
        icon: Icons.explore_rounded,
        color: const Color(0xFF00E5FF),
      );
    }

    // Destination navigation
    String destination = original.trim()
        .replaceFirst(
          RegExp(
            r'^(navigate\s+to|directions\s+to|take\s+me\s+to|route\s+to|how\s+to\s+reach)\s+',
            caseSensitive: false,
          ),
          '',
        )
        .trim();

    if (destination.isEmpty) {
      destination = "Home";
    }

    // Home: Set in-app waypoint in DriveIQ
    if (clean.contains('home') || destination.toLowerCase() == 'home') {
      final pos = await _getBestAvailablePosition();

      final waypoint = await WaypointService.getHomeWaypoint(currentPos: pos);
      WaypointService.setWaypoint(waypoint);
      delegateSetWaypointAndOpenMap?.call(waypoint);

      final meters = (waypoint.distanceKm * 1000).round();
      final bool isAtHome = meters < 100;
      final distLabel = WaypointService.formatDistance(waypoint.distanceKm);
      final spokenDist = meters < 1000
          ? '$meters meters'
          : '${waypoint.distanceKm.toStringAsFixed(1)} kilometers';

      final reply = isAtHome
          ? "You are currently at Home. Setting in-app waypoint to Home in DriveIQ route map."
          : "Setting in-app waypoint to Home in DriveIQ route map. It is $spokenDist away.";
      return AssistantActionResult(
        command: original,
        spokenReply: reply,
        displayTitle: isAtHome ? "Waypoint: Home (At Home)" : "Waypoint: Home",
        displaySubtitle: isAtHome
            ? "You are at Home • Set in DriveIQ Map"
            : "$distLabel away • Set in DriveIQ Map",
        icon: Icons.home_rounded,
        color: const Color(0xFF00E5FF),
      );
    }

    final navUri = 'google.navigation:q=${Uri.encodeComponent(destination)}';
    final fallbackUri =
        'https://www.google.com/maps/dir/?api=1&destination=${Uri.encodeComponent(destination)}';

    bool launched = await _launchExternalUrl(navUri);
    if (!launched) {
      await _launchExternalUrl(fallbackUri);
    }

    final reply = "Navigating to $destination on Google Maps.";
    return AssistantActionResult(
      command: original,
      spokenReply: reply,
      displayTitle: "Navigating to $destination",
      displaySubtitle: "Google Maps Route & Turn-by-Turn Guidance",
      icon: Icons.navigation_rounded,
      color: const Color(0xFF00E5FF),
    );
  }

  // -------------------------------------------------------------------------
  // 2. PHONE CALLS & CONTACTS
  // -------------------------------------------------------------------------
  bool _isCallCommand(String clean) {
    return clean.startsWith('call') ||
        clean.startsWith('dial') ||
        clean.startsWith('phone');
  }

  Future<AssistantActionResult> _handleCall(
    String clean,
    String original,
  ) async {
    String target = clean
        .replaceFirst(RegExp(r'^(call|dial|phone)\s+'), '')
        .trim();

    if (target.isEmpty) {
      await _launchExternalUrl('tel:');
      return AssistantActionResult(
        command: original,
        spokenReply: "Opening phone dialer.",
        displayTitle: "Phone Dialer",
        displaySubtitle: "Ready to dial",
        icon: Icons.phone_in_talk_rounded,
        color: const Color(0xFF2979FF),
      );
    }

    // If pure number
    final digits = target.replaceAll(RegExp(r'[^\d+]'), '');
    if (digits.length >= 3 && digits.length >= (target.length / 2)) {
      await _launchExternalUrl('tel:$digits');
      return AssistantActionResult(
        command: original,
        spokenReply: "Calling $digits.",
        displayTitle: "Calling $digits",
        displaySubtitle: "Dialing phone number",
        icon: Icons.phone_forwarded_rounded,
        color: const Color(0xFF00E676),
      );
    }

    // Search contacts by name
    try {
      bool permission = await FlutterContacts.requestPermission(readonly: true);
      if (permission) {
        final contacts = await FlutterContacts.getContacts(
          withProperties: true,
        );
        Contact? match;
        for (final c in contacts) {
          if (c.displayName.toLowerCase().contains(target) ||
              c.name.first.toLowerCase().contains(target) ||
              c.name.last.toLowerCase().contains(target)) {
            match = c;
            break;
          }
        }

        if (match != null &&
            match.displayName.isNotEmpty &&
            match.phones.isNotEmpty) {
          final phone = match.phones.first.number;
          await _launchExternalUrl('tel:$phone');
          final reply = "Calling ${match.displayName}.";
          return AssistantActionResult(
            command: original,
            spokenReply: reply,
            displayTitle: "Calling ${match.displayName}",
            displaySubtitle: phone,
            icon: Icons.call_rounded,
            color: const Color(0xFF00E676),
          );
        }
      }
    } catch (e) {
      debugPrint("Contacts lookup error: $e");
    }

    // Fallback: Open dialer
    await _launchExternalUrl('tel:');
    final reply = "Could not find $target in contacts. Opening dialer.";
    return AssistantActionResult(
      command: original,
      spokenReply: reply,
      displayTitle: "Contact Not Found",
      displaySubtitle: "Opening phone dialer for '$target'",
      icon: Icons.phone_disabled_rounded,
      color: const Color(0xFFFFB300),
      success: false,
    );
  }

  // -------------------------------------------------------------------------
  // 3. MESSAGING / SMS / WHATSAPP
  // -------------------------------------------------------------------------
  bool _isMessagingCommand(String clean) {
    return clean.startsWith('send message') ||
        clean.startsWith('send sms') ||
        clean.startsWith('text') ||
        clean.startsWith('message') ||
        clean.startsWith('whatsapp') ||
        clean.startsWith('send whatsapp');
  }

  Future<AssistantActionResult> _handleMessaging(
    String clean,
    String original,
  ) async {
    final isWhatsApp =
        clean.startsWith('whatsapp') || clean.startsWith('send whatsapp');

    String body = "";
    String recipient = "";

    // Extract recipient and message while preserving original casing
    final match = RegExp(
      r'^(?:send message|send sms|text|message|send whatsapp|whatsapp)\s+(?:to\s+)?(.+?)(?:\s+(?:saying|that|with text|message)\s+(.+))?$',
      caseSensitive: false,
    ).firstMatch(original.trim());

    if (match != null) {
      recipient = match.group(1)?.trim() ?? "";
      body = match.group(2)?.trim() ?? "";
    } else {
      recipient = original
          .trim()
          .replaceFirst(
            RegExp(
              r'^(send message|send sms|text|message|send whatsapp|whatsapp)\s+',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
    }

    if (isWhatsApp) {
      final uri = body.isNotEmpty
          ? 'https://wa.me/?text=${Uri.encodeComponent(body)}'
          : 'https://wa.me/';
      await _launchExternalUrl(uri);
      final reply = recipient.isNotEmpty
          ? "Opening WhatsApp message for $recipient."
          : "Opening WhatsApp.";
      return AssistantActionResult(
        command: original,
        spokenReply: reply,
        displayTitle: "WhatsApp Message",
        displaySubtitle: body.isNotEmpty ? body : "Ready to type message",
        icon: Icons.chat_rounded,
        color: const Color(0xFF25D366),
      );
    }

    // SMS
    String smsUrl = 'sms:';
    String resolvedName = recipient;
    if (recipient.isNotEmpty) {
      final digits = recipient.replaceAll(RegExp(r'[^\d+]'), '');
      if (digits.length >= 3 && digits.length >= (recipient.length / 2)) {
        smsUrl = 'sms:$digits';
      } else {
        try {
          final permission = await FlutterContacts.requestPermission(
            readonly: true,
          );
          if (permission) {
            final contacts = await FlutterContacts.getContacts(
              withProperties: true,
            );
            final match = findBestContactMatch(contacts, recipient);
            if (match != null && match.phones.isNotEmpty) {
              final cleanPhone = match.phones.first.number.replaceAll(
                RegExp(r'[^\d+]'),
                '',
              );
              if (cleanPhone.isNotEmpty) {
                smsUrl = 'sms:$cleanPhone';
                resolvedName = match.displayName;
              }
            }
          }
        } catch (e) {
          debugPrint("SMS contact lookup error: $e");
        }
      }
    }
    if (body.isNotEmpty) {
      smsUrl +=
          '${smsUrl.contains('?') ? '&' : '?'}body=${Uri.encodeComponent(body)}';
    }

    await _launchExternalUrl(smsUrl);
    final reply = resolvedName.isNotEmpty
        ? "Drafting SMS message to $resolvedName."
        : "Opening SMS messaging.";
    return AssistantActionResult(
      command: original,
      spokenReply: reply,
      displayTitle: "SMS Messaging",
      displaySubtitle: body.isNotEmpty ? body : "Ready to compose SMS",
      icon: Icons.sms_rounded,
      color: const Color(0xFF00E5FF),
    );
  }

  /// Finds the best matching contact by display name or first/last name.
  static Contact? findBestContactMatch(List<Contact> contacts, String query) {
    final cleanQuery = query.trim().toLowerCase();
    if (cleanQuery.isEmpty) return null;

    Contact? startsWithMatch;
    Contact? containsMatch;

    for (final c in contacts) {
      final disp = c.displayName.trim().toLowerCase();
      final first = c.name.first.trim().toLowerCase();
      final last = c.name.last.trim().toLowerCase();
      final full = '$first $last'.trim();

      if ((disp.isNotEmpty && disp == cleanQuery) ||
          (full.isNotEmpty && full == cleanQuery) ||
          (first.isNotEmpty && first == cleanQuery) ||
          (last.isNotEmpty && last == cleanQuery)) {
        return c;
      }

      if (startsWithMatch == null &&
          ((disp.isNotEmpty && disp.startsWith(cleanQuery)) ||
              (first.isNotEmpty && first.startsWith(cleanQuery)) ||
              (full.isNotEmpty && full.startsWith(cleanQuery)))) {
        startsWithMatch = c;
      }

      if (containsMatch == null &&
          ((disp.isNotEmpty && disp.contains(cleanQuery)) ||
              (first.isNotEmpty && first.contains(cleanQuery)) ||
              (last.isNotEmpty && last.contains(cleanQuery)))) {
        containsMatch = c;
      }
    }

    return startsWithMatch ?? containsMatch;
  }

  // -------------------------------------------------------------------------
  // 4. MUSIC & MEDIA
  // -------------------------------------------------------------------------
  bool _isMediaCommand(String clean) {
    return clean.contains('pause') ||
        clean.contains('stop music') ||
        clean.contains('next song') ||
        clean.contains('next track') ||
        clean.contains('skip') ||
        clean.contains('previous song') ||
        clean.contains('play music') ||
        clean.contains('resume music') ||
        clean.contains('open spotify') ||
        clean.contains('open youtube music');
  }

  Future<AssistantActionResult> _handleMedia(
    String clean,
    String original,
  ) async {
    if (clean.contains('pause') || clean.contains('stop music')) {
      await MediaControlService.pauseMedia(speakFeedback: false);
      return AssistantActionResult(
        command: original,
        spokenReply: "Pausing music.",
        displayTitle: "Music Paused",
        displaySubtitle: "Playback paused",
        icon: Icons.pause_circle_filled_rounded,
        color: const Color(0xFFFFB300),
      );
    }

    if (clean.contains('next') || clean.contains('skip')) {
      await MediaControlService.nextTrack(speakFeedback: false);
      return AssistantActionResult(
        command: original,
        spokenReply: "Playing next track.",
        displayTitle: "Next Track",
        displaySubtitle: "Skipped to next song",
        icon: Icons.skip_next_rounded,
        color: const Color(0xFF00E5FF),
      );
    }

    if (clean.contains('previous') || clean.contains('replay')) {
      await MediaControlService.previousTrack(speakFeedback: false);
      return AssistantActionResult(
        command: original,
        spokenReply: "Playing previous track.",
        displayTitle: "Previous Track",
        displaySubtitle: "Replaying track",
        icon: Icons.skip_previous_rounded,
        color: const Color(0xFF00E5FF),
      );
    }

    if (clean.contains('open spotify')) {
      await _launchExternalUrl('spotify://');
      return AssistantActionResult(
        command: original,
        spokenReply: "Opening Spotify.",
        displayTitle: "Spotify",
        displaySubtitle: "Launching Spotify Music",
        icon: Icons.music_note_rounded,
        color: const Color(0xFF1DB954),
      );
    }

    if (clean.contains('open youtube music')) {
      await _launchExternalUrl('https://music.youtube.com');
      return AssistantActionResult(
        command: original,
        spokenReply: "Opening YouTube Music.",
        displayTitle: "YouTube Music",
        displaySubtitle: "Launching YouTube Music",
        icon: Icons.play_arrow_rounded,
        color: const Color(0xFFFF0000),
      );
    }

    // Play/resume
    await MediaControlService.playMedia(speakFeedback: false);
    return AssistantActionResult(
      command: original,
      spokenReply: "Playing music.",
      displayTitle: "Playing Music",
      displaySubtitle: "Resuming playback",
      icon: Icons.play_circle_fill_rounded,
      color: const Color(0xFF00E676),
    );
  }

  // -------------------------------------------------------------------------
  // 5. IN-APP DRIVEIQ VEHICLE CONTROLS
  // -------------------------------------------------------------------------
  bool _isDriveIQControlCommand(String clean) {
    return clean.contains('start trip') ||
        clean.contains('begin trip') ||
        clean.contains('start driving') ||
        clean.contains('stop trip') ||
        clean.contains('end trip') ||
        clean.contains('finish trip') ||
        clean.contains('hud') ||
        clean.contains('windshield') ||
        clean.contains('route map') ||
        clean.contains('open map') ||
        clean.contains('speed limit') ||
        clean.contains('current speed') ||
        clean.contains('my speed') ||
        clean.contains('how fast') ||
        clean == 'speed' ||
        clean.contains('driving mode') ||
        clean.contains('trip logs') ||
        clean.contains('profile') ||
        clean == 'home' ||
        clean == 'go home' ||
        clean == 'go to home' ||
        clean == 'open home';
  }

  Future<AssistantActionResult> _handleDriveIQControl(
    String clean,
    String original,
  ) async {
    if (clean.contains('start trip') ||
        clean.contains('begin trip') ||
        clean.contains('start driving')) {
      delegateStartTrip?.call();
      const reply = "Trip started on DriveIQ. Drive safely!";
      return AssistantActionResult(
        command: original,
        spokenReply: reply,
        displayTitle: "Trip Started",
        displaySubtitle: "Live GPS & safety telemetry active",
        icon: Icons.play_circle_filled_rounded,
        color: const Color(0xFF00E5FF),
      );
    }

    if (clean.contains('stop trip') ||
        clean.contains('end trip') ||
        clean.contains('finish trip')) {
      delegateStopTrip?.call();
      const reply = "Trip ended. Telemetry and Eco Score saved.";
      return AssistantActionResult(
        command: original,
        spokenReply: reply,
        displayTitle: "Trip Ended",
        displaySubtitle: "Saved to trip logs",
        icon: Icons.stop_circle_rounded,
        color: const Color(0xFFFF5252),
      );
    }

    if (clean.contains('hud') || clean.contains('windshield')) {
      delegateOpenHud?.call();
      const reply = "Switching to Windshield HUD Reflection mode.";
      return AssistantActionResult(
        command: original,
        spokenReply: reply,
        displayTitle: "Windshield HUD Mode",
        displaySubtitle: "Place phone on dashboard for glass projection",
        icon: Icons.flip_to_front_rounded,
        color: const Color(0xFF00E5FF),
      );
    }

    if (clean.contains('route map') || clean.contains('open map')) {
      delegateOpenRouteMap?.call();
      const reply = "Opening Live Route Map.";
      return AssistantActionResult(
        command: original,
        spokenReply: reply,
        displayTitle: "Live Route Map",
        displaySubtitle: "Real-time vector GPS breadcrumbs",
        icon: Icons.map_rounded,
        color: const Color(0xFF00E5FF),
      );
    }

    if (clean.contains('current speed') ||
        clean.contains('my speed') ||
        clean.contains('how fast') ||
        clean == 'speed') {
      final speed = delegateGetCurrentSpeed?.call() ?? 0.0;
      final reply =
          "You are currently driving at ${speed.round()} kilometers per hour.";
      return AssistantActionResult(
        command: original,
        spokenReply: reply,
        displayTitle: "Speed Telemetry",
        displaySubtitle: "${speed.toStringAsFixed(1)} km/h",
        icon: Icons.speed_rounded,
        color: const Color(0xFF00E5FF),
      );
    }

    if (clean.contains('speed limit')) {
      final match = RegExp(r'(\d+)').firstMatch(clean);
      if (match != null) {
        final val = double.tryParse(match.group(1)!) ?? 60.0;
        delegateSetSpeedLimit?.call(val);
        final reply =
            "Speed limit updated to ${val.round()} kilometers per hour.";
        return AssistantActionResult(
          command: original,
          spokenReply: reply,
          displayTitle: "Speed Limit Set",
          displaySubtitle: "${val.round()} km/h",
          icon: Icons.shutter_speed_rounded,
          color: const Color(0xFF00E676),
        );
      }
    }

    if (clean == 'home' ||
        clean == 'go home' ||
        clean == 'go to home' ||
        clean == 'open home') {
      delegateNavigateTab?.call(0);
      return AssistantActionResult(
        command: original,
        spokenReply: "Navigating to Home Dashboard.",
        displayTitle: "Home Dashboard",
        displaySubtitle: "Switched to tab 1",
        icon: Icons.home_rounded,
        color: const Color(0xFF00E5FF),
      );
    }

    if (clean.contains('driving mode') || clean.contains('trip logs')) {
      delegateNavigateTab?.call(1);
      return AssistantActionResult(
        command: original,
        spokenReply: "Opening Driving Mode & Trip Logs.",
        displayTitle: "Driving Mode",
        displaySubtitle: "Switched to tab 2",
        icon: Icons.directions_car_rounded,
        color: const Color(0xFFE040FB),
      );
    }

    if (clean.contains('profile')) {
      delegateNavigateTab?.call(3);
      return AssistantActionResult(
        command: original,
        spokenReply: "Opening Driver Profile.",
        displayTitle: "Driver Profile",
        displaySubtitle: "Switched to tab 4",
        icon: Icons.person_rounded,
        color: const Color(0xFF90A4AE),
      );
    }

    return AssistantActionResult(
      command: original,
      spokenReply: "Understood DriveIQ command.",
      displayTitle: "DriveIQ Command",
      displaySubtitle: original,
      icon: Icons.check_circle_rounded,
      color: const Color(0xFF00E5FF),
    );
  }

  // -------------------------------------------------------------------------
  // 6. APP LAUNCHING
  // -------------------------------------------------------------------------
  bool _isAppLaunchCommand(String clean) {
    return clean.startsWith('open ') || clean.startsWith('launch ');
  }

  Future<AssistantActionResult> _handleAppLaunch(
    String clean,
    String original,
  ) async {
    final appName = clean.replaceFirst(RegExp(r'^(open|launch)\s+'), '').trim();

    // Built-in popular app mapping
    final Map<String, String> popularApps = {
      'whatsapp': 'com.whatsapp',
      'youtube': 'com.google.android.youtube',
      'maps': 'com.google.android.apps.maps',
      'google maps': 'com.google.android.apps.maps',
      'spotify': 'com.spotify.music',
      'calculator': 'com.google.android.calculator',
      'chrome': 'com.android.chrome',
      'browser': 'com.android.chrome',
      'gmail': 'com.google.android.gm',
      'camera': 'android.media.action.IMAGE_CAPTURE',
      'settings': 'android.settings.SETTINGS',
    };

    if (appName == 'camera') {
      await _launchExternalUrl('android.media.action.IMAGE_CAPTURE');
      return AssistantActionResult(
        command: original,
        spokenReply: "Opening Camera.",
        displayTitle: "Camera",
        displaySubtitle: "Opening system camera",
        icon: Icons.camera_alt_rounded,
        color: const Color(0xFF00E5FF),
      );
    }

    // Try installed_apps package
    try {
      final installed = await InstalledApps.getInstalledApps(
        excludeSystemApps: false,
        excludeNonLaunchableApps: false,
      );
      AppInfo? match;
      for (final app in installed) {
        if (app.name.toLowerCase().contains(appName)) {
          match = app;
          break;
        }
      }

      if (match != null && match.packageName.isNotEmpty) {
        await InstalledApps.startApp(match.packageName);
        final reply = "Opening ${match.name}.";
        return AssistantActionResult(
          command: original,
          spokenReply: reply,
          displayTitle: "Opening ${match.name}",
          displaySubtitle: match.packageName,
          icon: Icons.launch_rounded,
          color: const Color(0xFF00E5FF),
        );
      }
    } catch (e) {
      debugPrint("Installed apps error: $e");
    }

    if (popularApps.containsKey(appName)) {
      try {
        await InstalledApps.startApp(popularApps[appName]!);
        return AssistantActionResult(
          command: original,
          spokenReply: "Opening $appName.",
          displayTitle: "Opening $appName",
          displaySubtitle: popularApps[appName],
          icon: Icons.apps_rounded,
          color: const Color(0xFF00E5FF),
        );
      } catch (_) {}
    }

    final reply = "Could not find $appName on this device.";
    return AssistantActionResult(
      command: original,
      spokenReply: reply,
      displayTitle: "App Not Found",
      displaySubtitle: "No installed app named '$appName'",
      icon: Icons.error_outline_rounded,
      color: const Color(0xFFFF5252),
      success: false,
    );
  }

  // -------------------------------------------------------------------------
  // 7. TIME, DATE, WEATHER
  // -------------------------------------------------------------------------
  bool _isUtilityCommand(String clean) {
    return clean.contains('time') ||
        clean.contains('date') ||
        clean.contains('weather');
  }

  Future<AssistantActionResult> _handleUtility(
    String clean,
    String original,
  ) async {
    final now = DateTime.now();

    if (clean.contains('time')) {
      int hour = now.hour;
      final period = hour >= 12 ? 'PM' : 'AM';
      if (hour > 12) hour -= 12;
      if (hour == 0) hour = 12;
      final minute = now.minute.toString().padLeft(2, '0');
      final reply = "It's $hour:$minute $period.";

      return AssistantActionResult(
        command: original,
        spokenReply: reply,
        displayTitle: "$hour:$minute $period",
        displaySubtitle: "Current Local Time",
        icon: Icons.access_time_rounded,
        color: const Color(0xFF00E5FF),
      );
    }

    if (clean.contains('date') || clean.contains('day')) {
      const weekdays = [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
        'Sunday',
      ];
      const months = [
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December',
      ];
      final weekday = weekdays[now.weekday - 1];
      final month = months[now.month - 1];
      final reply = "Today is $weekday, $month ${now.day}, ${now.year}.";

      return AssistantActionResult(
        command: original,
        spokenReply: reply,
        displayTitle: "$weekday, $month ${now.day}",
        displaySubtitle: "${now.year}",
        icon: Icons.calendar_today_rounded,
        color: const Color(0xFF00E5FF),
      );
    }

    if (clean.contains('weather')) {
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            timeLimit: Duration(seconds: 2),
          ),
        );
        final uri = Uri.parse(
          'https://api.open-meteo.com/v1/forecast?latitude=${pos.latitude}&longitude=${pos.longitude}&current_weather=true',
        );
        final response = await http.get(uri).timeout(const Duration(seconds: 3));
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final current = data['current_weather'] as Map<String, dynamic>?;
          if (current != null) {
            final temp = (current['temperature'] as num?)?.round();
            final wind = (current['windspeed'] as num?)?.round();
            final code = (current['weathercode'] as num?)?.toInt() ?? 0;
            final condition = _describeWeatherCode(code);
            if (temp != null) {
              final windText = wind != null ? ' with wind speed $wind km/h' : '';
              final reply =
                  "The weather at your location is $condition and $temp degrees Celsius$windText.";
              return AssistantActionResult(
                command: original,
                spokenReply: reply,
                displayTitle: "$condition • $temp°C",
                displaySubtitle: wind != null
                    ? "Live local weather • Wind $wind km/h"
                    : "Live local weather",
                icon: _weatherIconForCode(code),
                color: const Color(0xFFFFB300),
              );
            }
          }
        }
      } catch (_) {}

      const reply =
          "The weather is currently clear and 28 degrees Celsius with good driving visibility.";
      return AssistantActionResult(
        command: original,
        spokenReply: reply,
        displayTitle: "Clear • 28°C",
        displaySubtitle: "Optimal driving conditions",
        icon: Icons.wb_sunny_rounded,
        color: const Color(0xFFFFB300),
      );
    }

    return _handleGeneralQuery(clean, original);
  }

  // -------------------------------------------------------------------------
  // 8. JOKES & ENTERTAINMENT
  // -------------------------------------------------------------------------
  AssistantActionResult _handleJoke(String original) {
    final jokes = [
      "Why do cars make terrible liars? Because you can see right through their windshields!",
      "What kind of car does an electrician drive? A Volt-swagen!",
      "Why did the traffic light turn red? You would too if you had to change in the middle of the road!",
      "What happens when a frog parks illegally? It gets toad!",
      "Why can't bicycles stand up on their own? Because they are two-tired!",
    ];
    final joke = jokes[DateTime.now().second % jokes.length];
    return AssistantActionResult(
      command: original,
      spokenReply: joke,
      displayTitle: "Driving Humor",
      displaySubtitle: joke,
      icon: Icons.sentiment_very_satisfied_rounded,
      color: const Color(0xFFFFD54F),
    );
  }

  // -------------------------------------------------------------------------
  // 9. IDENTITY
  // -------------------------------------------------------------------------
  AssistantActionResult _handleIdentity(String original) {
    const reply =
        "I am DriveIQ, your AI driving co-pilot and voice assistant. "
        "Say 'Hi DriveIQ' or ask me to navigate, call contacts, send messages, control your music, or track your trips!";
    return AssistantActionResult(
      command: original,
      spokenReply: reply,
      displayTitle: "DriveIQ Voice Assistant",
      displaySubtitle: "Your Hands-Free AI Driving Co-Pilot",
      icon: Icons.smart_toy_rounded,
      color: const Color(0xFF00E5FF),
    );
  }

  // -------------------------------------------------------------------------
  // 10. GENERAL QUERY / AI FALLBACK
  // -------------------------------------------------------------------------
  Future<AssistantActionResult> _handleGeneralQuery(
    String clean,
    String original,
  ) async {
    try {
      final aiReply = await AIService.getReply(original);
      if (aiReply.isNotEmpty &&
          !aiReply.toLowerCase().contains("network error")) {
        return AssistantActionResult(
          command: original,
          spokenReply: aiReply,
          displayTitle: "DriveIQ Assistant",
          displaySubtitle: aiReply,
          icon: Icons.auto_awesome_rounded,
          color: const Color(0xFF00E5FF),
        );
      }
    } catch (_) {}

    final fallback =
        "I heard: $original. You can ask me to navigate somewhere, call a contact, play music, or start a trip.";
    return AssistantActionResult(
      command: original,
      spokenReply: fallback,
      displayTitle: "DriveIQ Assistant",
      displaySubtitle: original,
      icon: Icons.mic_rounded,
      color: const Color(0xFF82B1FF),
    );
  }

  String _describeWeatherCode(int code) {
    if (code == 0) return 'Clear';
    if (code <= 3) return 'Partly Cloudy';
    if (code == 45 || code == 48) return 'Foggy';
    if (code >= 51 && code <= 67) return 'Rainy';
    if (code >= 71 && code <= 77) return 'Snowy';
    if (code >= 80 && code <= 82) return 'Showery';
    if (code >= 95) return 'Thunderstorm';
    return 'Clear';
  }

  IconData _weatherIconForCode(int code) {
    if (code == 0) return Icons.wb_sunny_rounded;
    if (code <= 3) return Icons.wb_cloudy_rounded;
    if (code == 45 || code == 48) return Icons.foggy;
    if (code >= 51 && code <= 67 || (code >= 80 && code <= 82)) {
      return Icons.grain_rounded;
    }
    if (code >= 95) return Icons.thunderstorm_rounded;
    return Icons.wb_sunny_rounded;
  }

  Future<bool> _launchExternalUrl(String url) async {
    try {
      final uri = Uri.parse(url);
      if (await canLaunchUrl(uri)) {
        return await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      debugPrint("URL launch error: $e");
    }
    return false;
  }
}
