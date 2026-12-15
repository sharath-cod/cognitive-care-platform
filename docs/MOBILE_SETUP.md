# Android setup for the mobile app

Run `bash scripts/bootstrap_mobile.sh` (needs Flutter and python3). It creates the Android project folder (`android/` inside mobile_app) and runs
`scripts/patch_android.py`, which is safe to run twice and was tested on sample Flutter templates (Kotlin and Groovy
Gradle files, manifest stays valid XML). It changes:

| File | Change | Why |
|---|---|---|
| AndroidManifest.xml | permissions: INTERNET, POST_NOTIFICATIONS, SCHEDULE_EXACT_ALARM, VIBRATE, RECEIVE_BOOT_COMPLETED, ACCESS_COARSE/FINE_LOCATION | server access, reminders, one-shot location for emergencies |
| AndroidManifest.xml | `<queries>` entry for the `tel:` scheme | the call buttons (Android 11+ package visibility) |
| AndroidManifest.xml | two flutter_local_notifications receivers | reminders still fire after a restart |
| AndroidManifest.xml | `usesCleartextTraffic="true"` | DEV ONLY, plain http to your computer. Remove for production and use HTTPS |
| app/build.gradle(.kts) | `minSdk 23` | flutter_secure_storage |
| app/build.gradle(.kts) | core library desugaring + dependency | flutter_local_notifications |

If you cannot run the script, make these edits by hand. `flutter_local_notifications` is pinned to the 17.x line
(`^17.2.2`): newer major versions changed the scheduling API, and `local_notification_port.dart` is written for 17.x.

Android 12+ may refuse exact alarms. The app then falls back to approximate times; reminders can arrive a few minutes
late. Android 13+ asks for the notification permission the first time reminders are scheduled.

NOT verified on a device: notifications after reboot, exact-alarm behaviour, call buttons, camera/gallery, GPS.
