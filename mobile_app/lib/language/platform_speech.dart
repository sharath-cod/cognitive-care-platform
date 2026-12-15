import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Thin adapters over the phone's own speech services. They are only used when
/// `voiceAvailability()` allows it. NOT TESTED on a device, and no language is marked tested.
/// Bhashini and Whisper are NOT integrated (see docs/VOICE_AND_LANGUAGE.md).
class PlatformSpeech {
  PlatformSpeech._();
  static final PlatformSpeech instance = PlatformSpeech._();

  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _sttReady = false;

  Future<bool> sttAvailable() async {
    if (_sttReady) return true;
    try {
      _sttReady = await _stt.initialize(onError: (e) => debugPrint('STT error: ${e.errorMsg}'));
    } catch (e) {
      debugPrint('STT init failed: $e');
    }
    return _sttReady;
  }

  /// [locale] like 'hi-IN'. Returns false if the phone cannot listen (no permission/service).
  Future<bool> listen(String locale, void Function(String text, bool isFinal) onResult) async {
    if (!await sttAvailable()) return false;
    await _stt.listen(
      localeId: locale.replaceAll('-', '_'),
      listenFor: const Duration(seconds: 12),
      pauseFor: const Duration(seconds: 3),
      onResult: (SpeechRecognitionResult r) => onResult(r.recognizedWords, r.finalResult),
    );
    return true;
  }

  Future<void> stopListening() => _stt.stop();
  bool get isListening => _stt.isListening;

  /// True only if the phone has a voice installed for this locale.
  Future<bool> ttsLocaleInstalled(String locale) async {
    try {
      return (await _tts.isLanguageAvailable(locale)) == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> speak(String text, String locale) async {
    try {
      if (!await ttsLocaleInstalled(locale)) return false;
      await _tts.setLanguage(locale);
      await _tts.speak(text);
      return true;
    } catch (e) {
      debugPrint('TTS failed: $e');
      return false;
    }
  }

  Future<void> stopSpeaking() => _tts.stop();
}
