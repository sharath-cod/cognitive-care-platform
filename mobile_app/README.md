# Cognitive Care - Flutter app (Android first)

Offline-first patient app. Stage 5 delivers the app shell, device setup, PIN sign-in (online and
offline), local SQLite storage and the sync queue. Games (Stage 6), memories/reminders UI
(Stage 7), voice (Stage 8) are NOT built yet; their tabs say so.

## First-time setup
    flutter --version            # needs Flutter >= 3.22 (Dart >= 3.4)
    bash ../scripts/bootstrap_mobile.sh   # creates android/, adds INTERNET permission, minSdk 23, runs pub get
    flutter analyze
    flutter test                 # needs libsqlite3 on the host (Linux: sudo apt install libsqlite3-dev)

## Run
Start the backend (`docker compose up --build` at repo root), then:

    # Android emulator (10.0.2.2 reaches your computer)
    flutter run
    # Real phone on the same Wi-Fi
    flutter run --dart-define=API_BASE_URL=http://<your-computer-ip>:8000
    flutter build apk --debug

Dev builds allow plain HTTP. Production must use HTTPS (remove `usesCleartextTraffic`).

## First launch flow
Onboarding -> Caregiver setup (internet needed once) -> choose/create the patient -> PIN.
After that the patient can open the app with the PIN even without internet.

## Game engine checks that do not need Flutter
    dart run tool/emit_game_ops.dart > ../backend/tests/fixtures/dart_engine_ops.json   # regenerate backend fixture
    flutter test test/game_engine_test.dart

## Language and voice checks that do not need Flutter
    dart run tool/emit_language_registry.dart > ../backend/tests/fixtures/dart_language_registry.json
    flutter test test/language_test.dart
Speech is NOT tested for any language. See docs/VOICE_AND_LANGUAGE.md before enabling or describing voice features.
