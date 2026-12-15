# Reminders, family memories, face recognition and safety (Stage 7)

## Reminders
- Kinds: medicine, appointment, meal, event, custom. Repeat: none, every day, every week (the engine also understands
  interval, BYDAY, COUNT, UNTIL, monthly and yearly rules coming from a caregiver). Works offline.
- Every change is saved locally and queued for sync. The next 14 days (at most 40 alerts) are scheduled as Android
  local notifications and re-scheduled after every change, after sign-in and after a sync brings new reminders.
- Times are wall-clock local time ("8:00 every day" stays 8:00). Alerts are scheduled as absolute instants.
- Not built: marking a reminder as "taken", spoken reminders (Stage 8), snooze.

## Family memories
Family members (name, relationship, description, photo) and memories (title, description, photo) are stored locally and
synced. PHOTOS STAY ON THE PHONE THAT TOOK THEM: only the file path is synced, there is no upload service, so
caregivers on the web dashboard cannot see the images yet.

## Face recognition: NOT built
Only the safety rules exist (`lib/safety/face_policy.dart`), tested in isolation:
- no matching at all without the patient's face_recognition consent;
- a face is "recognised" only above a high similarity AND clearly ahead of the runner-up;
- middling or ambiguous scores are shown as "not sure" and go to a caregiver; they are never announced as a name;
- low scores are "I do not recognise this person". An unknown face is never presented as family.
- No FaceNet/TensorFlow Lite model is bundled, there is no camera recognition screen and no enrolment screen.
  The thresholds (0.80 / 0.60 / margin 0.05) are PLACEHOLDERS, not validated on any data. They must be calibrated, and
  the model's fairness and error rates measured, before any real use. Embeddings are never stored on the server.

## Emergency help
- Home has an "I need help" button. Flow: press, then confirm (to avoid accidents), then the app asks the server up to 3
  times. It says "caregivers have been told" ONLY after the server confirmed it. Otherwise it says the alert could NOT
  be sent and shows call buttons: 112 and every caregiver phone number (cached on the phone from the last sync).
- The alert goes to caregivers inside the app/dashboard. It does NOT call emergency services and there is no SMS or
  push notification yet, so a caregiver only sees it when they open the app or dashboard.
- Location: only if the patient has consented to location sharing; one reading taken when the button is confirmed.
  There is NO continuous or background tracking.

## Wandering safety
Built and tested: the decision logic for a "safe zone" (`lib/safety/geofence.dart`: distance, several consecutive
readings outside before alerting, poor-accuracy readings ignored, cooldown between alerts).
Not built: collecting positions, a screen to set the safe zone, background operation, and sending a wandering alert.
So today the wandering workflow is: the patient presses "I need help" (with location, if consented) and a caregiver
is told. Do not describe the app as detecting or preventing wandering.

## Privacy and consent screen
Shows and changes five consents (caregiver sharing, location, face recognition, back-up, summaries). The server keeps the
official record, so changing needs internet and a PIN sign-in; the last known answers are cached for offline viewing.
Withdrawing caregiver sharing immediately removes caregivers' access (server-enforced and tested).

## Verification status
- EXECUTED with Dart 3.14.2: 102 pure-Dart tests (53 games + 49 for recurrence, alert scheduling, face policy, emergency
  flow, safe-zone logic), real analyzer clean on those files.
- EXECUTED: Dart parser accepted all 61 Dart files (syntax only); Android patch script tested on sample files;
  backend tests for the new caregiver-contact data (3) plus 70 re-run sync/notification/authorization tests.
- NOT EXECUTED: every Flutter screen, plugin adapters (notifications, camera/gallery, GPS, phone calls), widget tests.
