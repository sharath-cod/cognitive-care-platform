# Voice and language (Stage 9)

## Status table (the single source of truth is `lib/language/language_registry.dart` and `backend/app/languages.py`)
Interface translation, speech recognition (STT) and speech synthesis (TTS) are tracked SEPARATELY.
| Language | Screens | Listening (STT) | Speaking (TTS) |
|---|---|---|---|
| English | in progress | planned | planned |
| Hindi | in progress | planned | planned |
| Assamese, Meitei, Khasi, Bodo | planned | planned | planned |
| Mizo, Garo, Kokborok | registry only | registry only | registry only |

**Nothing is "tested".** A capability can only be set to `tested` together with recorded evidence (date, device, tester,
at least 20 real examples). Tests in both the app and the backend fail if something is marked tested without evidence, and
the backend refuses to store a speech language that is not tested.

## What is built
- **Registry + gating** (`voiceAvailability`): speech is OFF for every language until it is verified. A user can switch on
  "Voice (experimental)" in Settings; then listening and speaking are offered but labelled as untested. Registry-only and
  unknown languages never get speech.
- **Strings:** 100 interface strings in English and Hindi (navigation, Home, PIN, emergency, settings, voice, game titles).
  Tests check that both languages have the same keys, the same `{placeholders}`, no empty text, Devanagari in every Hindi
  string, and that every key used by a screen exists.
- **Voice commands** (`voice_commands.dart`): English, Hindi (Devanagari) and romanised Hindi ("madad"). Safety rules:
  help only OPENS the emergency screen (the confirm step still applies, so a mis-heard word can never send an alert);
  sentences with a negation ("I do not need help", "मुझे मदद नहीं चाहिए") are never acted on; two different actions at the
  same strength are treated as unclear; similar words ("helpful") do not trigger help.
- **Spoken text:** date, times and "read my reminders" in both languages.
- **Talk to me screen** (typing always works), a "Read my reminders aloud" button, a language support card in Settings.
- **Preferences sync:** language, text size and contrast are shared with the caregiver through the sync queue; a newer
  server value replaces the phone's value only if the phone has no unsent change.

## What is NOT built or NOT verified
- **No speech has been tested** with any real recogniser or voice, in any language. The adapters
  (`platform_speech.dart`: speech_to_text, flutter_tts) are untried on a device, and the Android permission/query changes
  are applied by `scripts/patch_android.py` (tested on sample files only).
- **Bhashini and Whisper are NOT integrated.** Only the phone's own speech services are wired. Bhashini needs registration,
  API keys and internet; Whisper on a phone is large and its Hindi quality for older voices and regional accents is unknown.
  Either would need its own tests, data-protection review (voice is personal data) and a decision about offline use.
- **Hindi text is unreviewed:** written by the developers, not checked by native speakers, caregivers or clinicians.
  Tone, politeness level (आप) and word choices need review before real use.
- **Coverage:** translated screens are Home, PIN, emergency, settings, voice, game list and game titles, and the bottom
  navigation. NOT translated yet: onboarding, caregiver setup, patient setup, reminders, memories/family, consent, progress,
  game instructions and all game content (picture names, word pairs, questions), sync messages. Hindi mode is therefore mixed.
- No Assamese, Meitei, Khasi or Bodo text, no regional-language speech, no spoken reminders from notifications
  (notifications are text; only the button reads reminders aloud).
- Voice commands are keyword-based, not a language model: unusual phrasing is "not understood".

## How to verify speech on a real phone (needed before anything is marked tested)
1. Install a debug build on a real Android phone with the language's voice and speech pack installed
   (Settings > Google > Speech). Use Settings > Voice (experimental).
2. For EACH language and EACH capability, a fluent speaker tests at least 20 realistic phrases:
   - Listening: say each command (see `voice_commands.dart`) in a normal voice; also with background noise and with an older
     or softer voice. Record: heard text, correct command Y/N.
   - Speaking: play the replies (date, reminders, confirmations) and rate: understandable, correct pronunciation of
     numbers/dates/names, natural pacing.
3. Decide a pass mark with a clinician or speech expert BEFORE testing (for example at least 90% of commands understood).
   Record failures, not just successes.
4. Only if it passes: add the `Evidence` entry in `language_registry.dart` and `EVIDENCE` in `backend/app/languages.py`,
   change the status to `tested`, regenerate the fixture
   (`dart run tool/emit_language_registry.dart > ../backend/tests/fixtures/dart_language_registry.json`) and run the tests.

## Verification status of this stage
- EXECUTED (Dart 3.14.2): 137 pure-Dart tests pass (35 new: registry gating, strings, voice commands in English / Hindi /
  romanised, negation and ambiguity safety, spoken dates and times, preference sync rule); the real analyzer is clean on
  the language files.
- EXECUTED: the Dart registry equals the backend registry (cross-check test); backend evidence rule tests (4 new) pass on
  the backend; the Android patch script handled fresh and already-patched manifests; all 71 Dart files parse; every
  translation key used by screens exists.
- NOT EXECUTED: every screen and plugin adapter in this stage; real speech of any kind.
- Bug found and fixed while wiring: the game screen was opened outside the signed-in provider scope, which would have
  crashed when starting a game (now uses `sessionRoute`). Other screens were re-checked for the same problem.
