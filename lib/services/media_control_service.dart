import 'dart:io';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_tts/flutter_tts.dart';

class MediaControlService {
  static const MethodChannel _channel = MethodChannel('com.driveiq.app/media');
  static final FlutterTts _tts = FlutterTts();
  static bool _ttsInitialized = false;

  static Future<void> _initTts() async {
    if (_ttsInitialized) return;
    try {
      await _tts.setLanguage("en-US");
      await _tts.setSpeechRate(0.5);
      await _tts.setVolume(1.0);
      _ttsInitialized = true;
    } catch (_) {}
  }

  /// Pause current background media (YouTube Music, Spotify, Local Player)
  static Future<bool> pauseMedia({bool speakFeedback = true}) async {
    await _initTts();
    try {
      if (Platform.isAndroid) {
        await _channel.invokeMethod('pause');
      }
      if (speakFeedback) {
        await _tts.speak("Pausing music.");
      }
      return true;
    } catch (e) {
      if (speakFeedback) {
        await _tts.speak("Unable to pause media.");
      }
      return false;
    }
  }

  /// Resume or play media
  static Future<bool> playMedia({bool speakFeedback = true}) async {
    await _initTts();
    try {
      if (Platform.isAndroid) {
        await _channel.invokeMethod('play');
      }
      if (speakFeedback) {
        await _tts.speak("Resuming playback.");
      }
      return true;
    } catch (e) {
      if (speakFeedback) {
        await _tts.speak("Unable to resume media.");
      }
      return false;
    }
  }

  /// Skip to next song
  static Future<bool> nextTrack({bool speakFeedback = true}) async {
    await _initTts();
    try {
      if (Platform.isAndroid) {
        await _channel.invokeMethod('next');
      }
      if (speakFeedback) {
        await _tts.speak("Skipping to next track.");
      }
      return true;
    } catch (e) {
      if (speakFeedback) {
        await _tts.speak("Unable to skip track.");
      }
      return false;
    }
  }

  /// Return to previous song or restart track
  static Future<bool> previousTrack({bool speakFeedback = true}) async {
    await _initTts();
    try {
      if (Platform.isAndroid) {
        await _channel.invokeMethod('previous');
      }
      if (speakFeedback) {
        await _tts.speak("Playing previous track.");
      }
      return true;
    } catch (e) {
      if (speakFeedback) {
        await _tts.speak("Unable to go back.");
      }
      return false;
    }
  }

  /// Stop media playback completely
  static Future<bool> stopMedia({bool speakFeedback = true}) async {
    await _initTts();
    try {
      if (Platform.isAndroid) {
        await _channel.invokeMethod('stop');
      }
      if (speakFeedback) {
        await _tts.speak("Stopping media.");
      }
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Check if Android Notification Listener permission is granted
  static Future<bool> isNotificationAccessGranted() async {
    if (!Platform.isAndroid) return true;
    try {
      final bool? isGranted = await _channel.invokeMethod<bool>('isNotificationAccessGranted');
      return isGranted ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Open Android Notification Access settings so user can grant permission
  static Future<void> openNotificationAccessSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('openNotificationAccessSettings');
    } catch (_) {}
  }

  /// Query metadata for the currently active background session
  static Future<Map<String, dynamic>> getCurrentTrackInfo() async {
    if (!Platform.isAndroid) return {'hasActiveSession': false, 'isPlaying': false};
    try {
      final dynamic raw = await _channel.invokeMethod('getCurrentTrackInfo');
      if (raw is Map) {
        return Map<String, dynamic>.from(raw);
      }
    } catch (_) {}
    return {'hasActiveSession': false, 'isPlaying': false};
  }

  /// Parse spoken voice text and execute media intent commands
  static Future<bool> handleMediaCommand(String command) async {
    final cleanCommand = command.toLowerCase().trim();
    if (cleanCommand.isEmpty) return false;

    // 1. Pause / Stop commands (handles "pause song", "stop song", "pause", etc.)
    final isPauseCommand = cleanCommand == 'pause' ||
        cleanCommand == 'stop' ||
        cleanCommand.contains('pause song') ||
        cleanCommand.contains('pause music') ||
        cleanCommand.contains('pause track') ||
        cleanCommand.contains('pause playback') ||
        cleanCommand.contains('stop song') ||
        cleanCommand.contains('stop music') ||
        cleanCommand.contains('stop track') ||
        cleanCommand.contains('stop playback') ||
        cleanCommand.contains('pause the') ||
        cleanCommand.contains('stop the');

    if (isPauseCommand) {
      return await pauseMedia();
    }

    // 2. Next track commands (handles "next song", "skip song", "next track", "skip", etc.)
    final isNextCommand = cleanCommand == 'next' ||
        cleanCommand == 'skip' ||
        cleanCommand.contains('next song') ||
        cleanCommand.contains('skip song') ||
        cleanCommand.contains('next track') ||
        cleanCommand.contains('skip track') ||
        cleanCommand.contains('play next') ||
        cleanCommand.contains('change song') ||
        cleanCommand.contains('forward song');

    if (isNextCommand) {
      return await nextTrack();
    }

    // 3. Previous track commands (handles "previous song", "last song", "replay", etc.)
    final isPreviousCommand = cleanCommand == 'previous' ||
        cleanCommand == 'back' ||
        cleanCommand == 'replay' ||
        cleanCommand.contains('previous song') ||
        cleanCommand.contains('replay song') ||
        cleanCommand.contains('previous track') ||
        cleanCommand.contains('last song') ||
        cleanCommand.contains('prior song') ||
        cleanCommand.contains('back song') ||
        cleanCommand.contains('play previous');

    if (isPreviousCommand) {
      return await previousTrack();
    }

    // 4. Play / Resume commands (handles "play music", "play song", "resume", etc.)
    final isPlayCommand = cleanCommand == 'play' ||
        cleanCommand == 'resume' ||
        cleanCommand.contains('play music') ||
        cleanCommand.contains('play song') ||
        cleanCommand.contains('play track') ||
        cleanCommand.contains('resume music') ||
        cleanCommand.contains('resume song') ||
        cleanCommand.contains('resume track') ||
        cleanCommand.contains('resume playback') ||
        cleanCommand.contains('start music');

    if (isPlayCommand) {
      // First try to resume currently active player session
      final trackInfo = await getCurrentTrackInfo();
      if (trackInfo['hasActiveSession'] == true) {
        return await playMedia();
      }

      // If no active session was paused, launch preferred music player
      await _initTts();
      await _tts.speak("Opening music player.");
      final opened = await _openApp('spotify://') ||
          await _openApp('vnd.youtube.music://') ||
          await _openApp('https://music.youtube.com');
      return opened;
    }

    // 5. Explicit app launch commands
    if (cleanCommand.contains('open spotify') || cleanCommand.contains('launch spotify')) {
      await _initTts();
      await _tts.speak("Opening Spotify.");
      return await _openApp('spotify://');
    }

    if (cleanCommand.contains('open youtube music') || cleanCommand.contains('open yt music')) {
      await _initTts();
      await _tts.speak("Opening YouTube Music.");
      return await _openApp('https://music.youtube.com');
    }

    return false;
  }

  static Future<bool> _openApp(String urlScheme) async {
    final Uri uri = Uri.parse(urlScheme);
    try {
      if (await canLaunchUrl(uri)) {
        return await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
    return false;
  }
}