# User guide

> The patient app was written from this design but **has never been run on a phone**. Screens and behaviour described in
> Part A are what the code is meant to do; expect some differences until it has been tested. Part B (dashboard) was tested.

**Important for everyone:** this system supports daily routines. It does **not** diagnose, treat or screen for any condition,
and it is **not** an emergency service. In an emergency call **112** (or your local emergency number).

---
## Part A. For the patient (the Android app)

### Signing in
Your caregiver sets up the phone once (see Part B). After that, open the app and type your **PIN** (4 to 6 digits) and press
**OK**. It works without internet. After 5 wrong PINs the app locks for 15 minutes: ask your caregiver.

### Home
You see a greeting, a red **I need help** button, today's reminders, and buttons for games, memories and **Talk to me**.
A small line tells you whether your things are only on the phone, or confirmed by the server:
- phone icon: saved on this phone only (it will be shared when you are online);
- cloud with a tick: confirmed by the server.

### Games
Seven short games: Memory Matching, Picture Recognition, Pattern Recognition, Word Association, Number Sequence,
Attention Training, and Today and Around Me. Each shows how to play and suggests a level. You can pick another level.
There is no time pressure in the question games. You can ask for a **hint**. You can stop at any time and what you did is kept.
If you are slow, the app gives you more time. If you do not touch the screen for a while it offers help and then a rest.
Your results appear in **Progress**. Scores are for fun and practice, **not** a medical test.

### Reminders
Open **All my reminders** on Home. Add a reminder for medicine, an appointment, a meal or an event; choose the day and time
and whether it repeats every day or week. Reminders ring even without internet. (Android may ask for permission to send
notifications and set alarms: please allow them.) Note that a reminder's words may show on the phone's lock screen.

### Family and memories
In **Memories**, add the people who matter to you (name, who they are to you, a photo) and favourite memories. Photos stay on
this phone and are not uploaded.

### Emergency help
1. Press **I need help**.
2. Press **Yes, send the alert** (the second press stops accidents).
3. The app tells your caregivers. It says "Your caregivers have been told" **only** when the server confirmed it.
If it cannot reach the server it says the alert was **not** sent and shows call buttons for **112** and your caregivers.
If you agreed to share your location, one location reading is sent with the alert. The app does not track you.

### Talk to me (voice)
You can type commands such as "games", "reminders", "what day is it" (English or Hindi). Speaking and listening are
**experimental and switched off** until you turn on *Voice (experimental)* in Settings, because no language has been fully
tested. Saying "help" only opens the emergency screen; you still have to confirm.

### Settings
Text size, high contrast, language (English or Hindi; some screens are still English), the language support table,
**Privacy and consent** (what is shared with whom; changing it needs internet), **Sync now**, and **Lock the app**.

---
## Part B. For caregivers (the web dashboard)

### First-time setup
1. Open the dashboard and choose **Create a caregiver account** (name, email, password of at least 10 characters; your phone
   number is shown to the patient so they can call you).
2. **Add a new patient**: name, optional birth year, a PIN of 4 to 6 digits, and tick the box confirming the patient agrees
   that caregivers can see their activity. (If the patient cannot understand or agree, stop and take advice: see
   [PRIVACY_AND_ETHICS.md](PRIVACY_AND_ETHICS.md).)
3. On the patient's phone: open the app, choose **Caregiver setup**, sign in, pick the patient, then type the PIN together.
   This step needs internet once.

### The patient page
- **Overview**: edit name and birth year, reset the PIN, see who has access, create a **pairing code** for another caregiver
  (valid once, 15 minutes: tell it to the person yourself), remove access, download or erase the patient's data, and read the activity log.
- **Game activity**: every game with level, score, right answers, answer time. A stopped game is shown as "Stopped early".
- **Progress**: last 7, 30 or 90 days; games played, days played, right answers, usual answer time; weekly chart and per-game table;
  "Show the numbers" gives a table behind each chart.
- **Reminders**, **Family & memories**: add and change; changes reach the phone the next time it is online.
- **Alerts**: emergency alerts and other notices. A red banner shows on every page. The dashboard checks every 30 seconds
  and **only works while it is open**: do not rely on it for emergencies.
- **Consent**: what the patient agreed to. Withdrawing "Share activity with caregivers" removes **your** access at once, and
  only the patient can restore it.
- **Reports**: the activity assessment, review notes and a report to show a clinician.
- **Language**: screen language, text size, contrast.

### Linking a second caregiver
Caregiver A creates a pairing code on the Overview tab and tells caregiver B. B signs in, enters the code under
**Link to a patient with a pairing code**. Codes work once and expire; entering many wrong codes locks B out for a while.

### Reading the activity assessment (please read carefully)
It compares how games went in the last 2 weeks with the 6 weeks before, for this person only, at the same game levels.
- **Not enough data yet**: too few games to compare.
- **No sustained change noted**: nothing changed by more than the thresholds in both halves of the recent two weeks.
- **One / several sustained changes noted**: for example right answers lower, slower answers, fewer days played, more games stopped.
It **does not say why**. Tiredness, low mood, illness, a new phone, a different helper, pain, noise, or the app itself can all change results.
It is **not** a test for dementia. If you are worried about memory or thinking, take the person to a doctor, and you can
share the **clinician report** (Reports -> pick an assessment -> Open the clinician report -> Print or Download).
You can mark an assessment as "needing clinician review" and later record the clinician's name and note; the name is typed by
you and is not verified.
The assessment needs the patient's agreement to "Activity summaries" (Consent tab).

### Emergency alerts: what to do
Read the message, **call the patient**, and if there is danger call 112. Then mark the alert as read.

### Data: download and erase
Overview -> **Download all data** gives a file with everything the server holds (no passwords or PINs). **Erase all data** deletes the
patient and everything linked to them for good; only the patient or the main caregiver can do it, after typing the name. Data that
exists only on the patient's phone (such as photos) must be removed from the phone.

---
## FAQ
**The patient forgot the PIN.** Overview -> Reset the patient's PIN.
**The phone shows "Sign in while online".** The server token expired. Open the app with internet and type the PIN.
**A reminder did not ring.** Check notification and alarm permissions and battery saver settings; this has not been tested on real phones.
**Can the app tell me if my parent has dementia?** No. See above.
**Can it stop my parent from wandering?** No. It can send an alert when they press the button. Do not rely on it for safety.
**Is Hindi available?** Screens are partly translated and have not been checked by native speakers; speech is untested.
