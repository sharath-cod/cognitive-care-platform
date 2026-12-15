/// Language support registry. INTERFACE TRANSLATION, SPEECH RECOGNITION (STT) and SPEECH SYNTHESIS (TTS)
/// are tracked separately, and a capability may only be `tested` when real test evidence is recorded.
/// Nothing is `tested` yet. This file must stay in step with backend/app/languages.py (a test checks it).
enum Support { registryOnly, planned, inProgress, tested }

String supportName(Support s) {
  switch (s) {
    case Support.registryOnly:
      return 'registry_only';
    case Support.planned:
      return 'planned';
    case Support.inProgress:
      return 'in_progress';
    case Support.tested:
      return 'tested';
  }
}

/// Proof that a capability was tried with real examples on a real device.
class Evidence {
  const Evidence({required this.testedOn, required this.device, required this.tester, required this.examples});
  final String testedOn; // ISO date
  final String device;
  final String tester; // a native/fluent speaker
  final int examples; // number of real phrases checked
}

class LanguageInfo {
  const LanguageInfo({
    required this.code,
    required this.name,
    required this.nativeName,
    required this.interface,
    required this.stt,
    required this.tts,
    this.sttLocale,
    this.ttsLocale,
    this.interfaceEvidence,
    this.sttEvidence,
    this.ttsEvidence,
  });

  final String code;
  final String name;
  final String nativeName;
  final Support interface;
  final Support stt;
  final Support tts;

  /// Android locale ids to request from the platform speech services (only used when allowed).
  final String? sttLocale;
  final String? ttsLocale;
  final Evidence? interfaceEvidence;
  final Evidence? sttEvidence;
  final Evidence? ttsEvidence;

  bool get interfaceUsable => interface == Support.inProgress || interface == Support.tested;
  bool get speechRecognitionVerified => stt == Support.tested && sttEvidence != null;
  bool get speechSynthesisVerified => tts == Support.tested && ttsEvidence != null;
}

const List<LanguageInfo> kLanguages = <LanguageInfo>[
  LanguageInfo(code: 'en', name: 'English', nativeName: 'English', interface: Support.inProgress,
      stt: Support.planned, tts: Support.planned, sttLocale: 'en-IN', ttsLocale: 'en-IN'),
  LanguageInfo(code: 'hi', name: 'Hindi', nativeName: '\u0939\u093F\u0928\u094D\u0926\u0940', interface: Support.inProgress,
      stt: Support.planned, tts: Support.planned, sttLocale: 'hi-IN', ttsLocale: 'hi-IN'),
  LanguageInfo(code: 'as', name: 'Assamese', nativeName: '\u0985\u09B8\u09AE\u09C0\u09AF\u09BC\u09BE', interface: Support.planned,
      stt: Support.planned, tts: Support.planned, sttLocale: 'as-IN', ttsLocale: 'as-IN'),
  LanguageInfo(code: 'mni', name: 'Meitei (Manipuri)', nativeName: 'Meiteilon', interface: Support.planned,
      stt: Support.planned, tts: Support.planned),
  LanguageInfo(code: 'kha', name: 'Khasi', nativeName: 'Ka Ktien Khasi', interface: Support.planned,
      stt: Support.planned, tts: Support.planned),
  LanguageInfo(code: 'brx', name: 'Bodo', nativeName: 'Bodo', interface: Support.planned,
      stt: Support.planned, tts: Support.planned),
  LanguageInfo(code: 'lus', name: 'Mizo', nativeName: 'Mizo', interface: Support.registryOnly,
      stt: Support.registryOnly, tts: Support.registryOnly),
  LanguageInfo(code: 'grt', name: 'Garo', nativeName: 'Garo', interface: Support.registryOnly,
      stt: Support.registryOnly, tts: Support.registryOnly),
  LanguageInfo(code: 'trp', name: 'Kokborok', nativeName: 'Kokborok', interface: Support.registryOnly,
      stt: Support.registryOnly, tts: Support.registryOnly),
];

LanguageInfo? languageByCode(String code) {
  for (final LanguageInfo l in kLanguages) {
    if (l.code == code) return l;
  }
  return null;
}

/// Same shape as the backend `GET /languages` response.
List<Map<String, String>> languageRegistryJson() => <Map<String, String>>[
      for (final LanguageInfo l in kLanguages)
        <String, String>{
          'code': l.code,
          'name': l.name,
          'interface_translation': supportName(l.interface),
          'speech_recognition': supportName(l.stt),
          'speech_synthesis': supportName(l.tts),
        },
    ];

/// What voice features may be offered right now for a language.
class VoiceAvailability {
  const VoiceAvailability({required this.canListen, required this.canSpeak, required this.experimental, required this.reason});
  final bool canListen;
  final bool canSpeak;

  /// True when the features are on only because the user switched on "experimental voice".
  final bool experimental;
  final String reason;
}

/// Verified speech is offered normally. Unverified speech is offered ONLY if the user explicitly
/// switches on experimental mode, and the UI must say it has not been tested. Registry-only and
/// unknown languages never get speech.
VoiceAvailability voiceAvailability(String languageCode,
    {required bool experimentalOn, List<LanguageInfo> languages = kLanguages}) {
  LanguageInfo? l;
  for (final LanguageInfo x in languages) {
    if (x.code == languageCode) l = x;
  }
  if (l == null || l.stt == Support.registryOnly && l.tts == Support.registryOnly) {
    return const VoiceAvailability(canListen: false, canSpeak: false, experimental: false, reason: 'unsupported');
  }
  final bool listenVerified = l.speechRecognitionVerified;
  final bool speakVerified = l.speechSynthesisVerified;
  final bool listen = listenVerified || (experimentalOn && l.sttLocale != null);
  final bool speak = speakVerified || (experimentalOn && l.ttsLocale != null);
  final bool experimental = (listen && !listenVerified) || (speak && !speakVerified);
  return VoiceAvailability(
    canListen: listen,
    canSpeak: speak,
    experimental: experimental,
    reason: listen || speak ? (experimental ? 'experimental' : 'verified') : 'not_tested',
  );
}
