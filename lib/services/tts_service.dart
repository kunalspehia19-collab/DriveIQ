import 'package:flutter_tts/flutter_tts.dart';
import 'package:flutter/foundation.dart';

class TTSService {
  static final FlutterTts _tts = FlutterTts();
  static bool _isInitialized = false;

  /// 🔥 INIT (SAFE + FALLBACK)
  static Future<void> init() async {
    try {
      // Try Indian voice
      try {
        await _tts.setLanguage("en-IN");
      } catch (_) {
        await _tts.setLanguage("en-US"); // fallback
      }

      await _tts.setSpeechRate(0.45);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);

      await _tts.awaitSpeakCompletion(true);

      _isInitialized = true;
      debugPrint("✅ TTS Initialized");
    } catch (e) {
      _isInitialized = false;
      debugPrint("❌ TTS Init Error: $e");
    }
  }

  /// 🔊 SPEAK (FORCED SAFE)
  static Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;

    try {
      if (!_isInitialized) {
        await init(); // 🔥 auto fix if not initialized
      }

      await _tts.stop();

      debugPrint("🔊 Speaking: $text");

      await _tts.speak(text);
    } catch (e) {
      debugPrint("❌ Speak Error: $e");
    }
  }

  static Future<void> stop() async {
    await _tts.stop();
  }
}