# Cognitive Care – native Android app (Kotlin, Jetpack Compose)

Native Kotlin client for the FastAPI backend deployed on Render (`ccp-backend`).
It follows the same flow and sync protocol as the Flutter app in `mobile_app/` (see `docs/SYNC.md`).

## Build
1. Open this folder in **Android Studio** (Ladybug or newer, JDK 17). Let Gradle sync.
2. Backend URL: `gradle.properties` -> `API_BASE_URL` (default `https://ccp-backend.onrender.com`).
   Change it to your real Render URL if it differs, or pass `-PAPI_BASE_URL=https://...`.
3. Run on a device/emulator (Android 8.0+), or *Build > Build APK(s)*.

## What it does
- **Setup (once, online):** caregiver signs in or registers -> picks or creates the patient -> phone remembers the patient. The caregiver token is dropped immediately.
- **Daily:** patient enters PIN (`/auth/patients/login`). If the server is unreachable, an offline PBKDF2 PIN check is used (5 wrong tries lock it for 15 min).
- **Offline-first data:** reminders, family, memories and game results are saved on the phone and queued; `POST /sync/push` then `GET /sync/pull` run after every change and every 60 s. Failed syncs never delete local data.
- **Games:** Memory Matching, Number Sequence, Pattern Recognition, Word Association, Attention Training, Orientation, with one-step adaptive difficulty. (Picture Recognition is not included.)
- **Reminders:** local notifications via AlarmManager, with daily/weekly repeat.
- **Help button:** two-step confirm -> `POST /patients/{id}/emergency-alerts`; on failure shows "Call 112" and caregiver call buttons. It does not call emergency services.

## Not built / honest limits
- Never compiled or run on a device in the environment that produced it (no Android SDK there). Expect to fix small compile errors on first build.
- Free Render service sleeps: the first request after idle can take ~1 minute.
- Alarms use `setAndAllowWhileIdle` (can be a few minutes late in Doze mode).
- No photos, voice, face recognition, location sharing or push (FCM) yet.
- The patient token is held in memory only, so after an app restart the PIN must be entered again to sync.
