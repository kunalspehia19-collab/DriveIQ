import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phone_state/phone_state.dart';
import 'package:another_telephony/telephony.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CallAutoResponderService {
  static final Telephony _telephony = Telephony.instance;
  static const MethodChannel _callChannel = MethodChannel('com.driveiq.app/calls');

  static const Duration repeatCallWindow = Duration(minutes: 5);
  static const Duration _duplicateRingDebounce = Duration(seconds: 2);

  // Track call counts and timestamps per normalized phone number
  static final Map<String, int> _callTracker = {};
  static final Map<String, DateTime> _lastCallTime = {};
  static String? _activeRingingNumber;
  static DateTime? _lastRingProcessedAt;
  static bool _didAutoAnswerActiveCall = false;

  static StreamSubscription<PhoneState>? _phoneStateSubscription;
  static bool _isDrivingModeActive = false;

  // Testable hooks (defaulting to live Telephony & MethodChannel)
  @visibleForTesting
  static Future<void> Function(String to, String message)? smsSenderOverride;
  @visibleForTesting
  static Future<bool> Function()? endCallOverride;
  @visibleForTesting
  static Future<String> Function()? autoAnswerOverride;
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  static bool get isDrivingModeActive => _isDrivingModeActive;

  /// Request essential Android permissions for phone state, answering/cutting calls,
  /// reading call log (for caller number), Bluetooth routing, and sending SMS.
  static Future<bool> requestPermissions() async {
    final statuses = await [
      Permission.phone,
      Permission.sms,
      Permission.bluetoothConnect,
    ].request();

    final isGranted = (statuses[Permission.phone]?.isGranted ?? false) &&
        (statuses[Permission.sms]?.isGranted ?? false);

    if (!isGranted) {
      debugPrint('Warning: Phone or SMS permissions were denied by the user.');
    }

    return isGranted;
  }

  /// Start monitoring incoming calls during active Driving Mode / Trip
  static Future<void> startListening({required bool isDrivingMode}) async {
    _isDrivingModeActive = isDrivingMode;

    if (!_isDrivingModeActive) {
      stopListening();
      return;
    }

    final hasPermissions = await requestPermissions();
    if (!hasPermissions) {
      debugPrint('Cannot start call monitoring: Required permissions missing.');
      return;
    }

    await _phoneStateSubscription?.cancel();
    _phoneStateSubscription = PhoneState.stream.listen((PhoneState state) async {
      if (!_isDrivingModeActive) return;

      if (state.status == PhoneStateStatus.CALL_ENDED ||
          state.status == PhoneStateStatus.NOTHING) {
        _activeRingingNumber = null;
        if (_didAutoAnswerActiveCall) {
          _didAutoAnswerActiveCall = false;
          try {
            await _callChannel.invokeMethod('resetAudioRouting');
          } catch (_) {}
        }
        return;
      }

      if (state.status == PhoneStateStatus.CALL_STARTED) {
        _activeRingingNumber = null;
        return;
      }

      if (state.status == PhoneStateStatus.CALL_INCOMING) {
        final rawNumber = (state.number ?? '').trim();
        if (rawNumber.isEmpty || rawNumber.toLowerCase() == 'unknown') {
          // Android 9+ often fires an initial RINGING broadcast with null number
          // milliseconds before the broadcast containing EXTRA_INCOMING_NUMBER.
          return;
        }
        debugPrint('Incoming call detected: $rawNumber');
        await handleIncomingCall(rawNumber);
      }
    });

    debugPrint('CallAutoResponderService started listening successfully.');
  }

  /// Stop listening and reset tracking session when trip / driving mode ends
  static void stopListening() {
    _isDrivingModeActive = false;
    _phoneStateSubscription?.cancel();
    _phoneStateSubscription = null;
    _callTracker.clear();
    _lastCallTime.clear();
    _activeRingingNumber = null;
    _lastRingProcessedAt = null;
    _didAutoAnswerActiveCall = false;
    debugPrint('CallAutoResponderService stopped.');
  }

  @visibleForTesting
  static void resetForTesting({bool drivingModeActive = false}) {
    _phoneStateSubscription?.cancel();
    _phoneStateSubscription = null;
    _callTracker.clear();
    _lastCallTime.clear();
    _activeRingingNumber = null;
    _lastRingProcessedAt = null;
    _didAutoAnswerActiveCall = false;
    _isDrivingModeActive = drivingModeActive;
    smsSenderOverride = null;
    endCallOverride = null;
    autoAnswerOverride = null;
    clock = DateTime.now;
  }

  @visibleForTesting
  static void notifyCallEndedForTesting() {
    _activeRingingNumber = null;
  }

  static String normalizePhoneNumber(String rawPhoneNumber) {
    String cleanNumber = rawPhoneNumber.replaceAll(RegExp(r'\D'), '');
    if (cleanNumber.length > 10) {
      cleanNumber = cleanNumber.substring(cleanNumber.length - 10);
    }
    return cleanNumber;
  }

  /// Process incoming caller logic:
  /// - 1st call: Send driving SMS + automatically cut the call
  /// - Repeat call in < 5 minutes: Automatically pick up and route to Bluetooth (if connected) or Speaker
  static Future<String> handleIncomingCall(String rawPhoneNumber) async {
    if (!_isDrivingModeActive) return 'ignored_inactive';

    final cleanNumber = normalizePhoneNumber(rawPhoneNumber);
    if (cleanNumber.isEmpty) {
      debugPrint('Unknown or hidden number detected. Skipping automated responder.');
      return 'ignored_unknown';
    }

    final now = clock();

    // Deduplicate multiple RINGING broadcasts emitted for the exact same ringing call
    if (_activeRingingNumber == cleanNumber &&
        _lastRingProcessedAt != null &&
        now.difference(_lastRingProcessedAt!) < _duplicateRingDebounce) {
      debugPrint('Duplicate ringing broadcast ignored for $cleanNumber.');
      return 'ignored_duplicate';
    }
    _activeRingingNumber = cleanNumber;
    _lastRingProcessedAt = now;

    final prefs = await SharedPreferences.getInstance();
    final bool enableVipBypass = prefs.getBool('ai_vip_bypass') ?? true;
    final bool autoSpeakerOnRepeat = prefs.getBool('ai_auto_speaker') ?? true;

    // Reset call counter if previous call was 5 minutes ago or older (>= 5 minutes)
    if (_lastCallTime.containsKey(cleanNumber)) {
      if (now.difference(_lastCallTime[cleanNumber]!) >= repeatCallWindow) {
        _callTracker[cleanNumber] = 0;
      }
    }

    final int currentCallCount = (_callTracker[cleanNumber] ?? 0) + 1;
    _callTracker[cleanNumber] = currentCallCount;
    _lastCallTime[cleanNumber] = now;

    debugPrint(
      'Processed Call from: $cleanNumber | Count within 5m: $currentCallCount',
    );

    if (currentCallCount == 1) {
      if (enableVipBypass && _isVipContact(cleanNumber)) {
        debugPrint('VIP contact detected. Bypassing auto-SMS and call cut.');
        return 'vip_bypass';
      }
      // 1st Call during trip -> Send driving SMS and automatically cut the call
      await _sendDrivingSms(rawPhoneNumber);
      await _endIncomingCall();
      return 'sms_and_cut';
    } else if (currentCallCount >= 2 && autoSpeakerOnRepeat) {
      // Repeat call in < 5 minutes -> Auto-answer and route to Bluetooth (if connected) or Speaker
      final route = await _autoAnswerCallAndRouteAudio();
      _didAutoAnswerActiveCall = route != 'failed';
      return 'answered_$route';
    }

    return 'ignored';
  }

  static bool _isVipContact(String number) {
    return false;
  }

  /// Auto Send SMS via telephony
  static Future<void> _sendDrivingSms(String phoneNumber) async {
    if (phoneNumber.isEmpty || phoneNumber.toLowerCase() == 'unknown') return;

    final prefs = await SharedPreferences.getInstance();
    final String emergencyKeyword = prefs.getString('ai_emergency_keyword') ?? 'URGENT';

    final String messageBody =
        "I am currently driving. Please call later or reply with '$emergencyKeyword' if it is urgent.";

    try {
      if (smsSenderOverride != null) {
        await smsSenderOverride!(phoneNumber, messageBody);
      } else {
        await _telephony.sendSms(
          to: phoneNumber,
          message: messageBody,
        );
      }
      debugPrint('Auto SMS sent successfully to $phoneNumber');
    } catch (e) {
      debugPrint('Failed to send auto SMS: $e');
    }
  }

  /// Automatically cut/reject the incoming call via TelecomManager
  static Future<bool> _endIncomingCall() async {
    try {
      if (endCallOverride != null) {
        return await endCallOverride!();
      }
      final bool? ended = await _callChannel.invokeMethod<bool>('endIncomingCall');
      debugPrint('Incoming call cut result: $ended');
      return ended ?? false;
    } on PlatformException catch (e) {
      debugPrint('Failed to end incoming call: ${e.message}');
      return false;
    } catch (e) {
      debugPrint('Unexpected error ending incoming call: $e');
      return false;
    }
  }

  /// Auto Answer incoming call and route audio directly to Bluetooth (if connected)
  /// or turn on phone speakerphone otherwise.
  static Future<String> _autoAnswerCallAndRouteAudio() async {
    try {
      if (autoAnswerOverride != null) {
        return await autoAnswerOverride!();
      }
      final String? route = await _callChannel.invokeMethod<String>('autoAnswerAndRouteAudio');
      debugPrint('Call answered automatically, audio routed to: $route');
      return route ?? 'failed';
    } on PlatformException catch (e) {
      debugPrint('Failed to answer call via native channel: ${e.message}');
      return 'failed';
    } catch (e) {
      debugPrint('Unexpected error during auto-answer invocation: $e');
      return 'failed';
    }
  }
}
