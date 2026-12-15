# Mobile app architecture (Stage 5)

```mermaid
flowchart TD
  UI[Screens] --> Auth[AuthController]
  UI --> Repo[Repository]
  Repo --> DB[(SQLite per patient)]
  Repo --> Q[sync_queue]
  Sync[SyncService] --> Q
  Sync --> DB
  Sync -->|push/pull| API[FastAPI backend]
  Auth -->|setup + PIN login| API
  Auth --> Pin[LocalPinVerifier + secure storage]
```

## Data rules
- Every write goes to the local DB and the sync queue in ONE transaction; the UI never waits for the network.
- One database file per patient (`cognitive_<patientId>.db`), so patients never share data on a device.
- Every synced row has `sync_state`: `local_only` (only on this phone), `synced` (confirmed by the server),
  `rejected` (server refused it; the data stays on the phone). The UI words this in plain language.
- Sync failure NEVER deletes local data. Failed operations back off 5 s, 10 s, 20 s ... up to 15 min and are
  retried with the SAME `client_op_id`, so the server de-duplicates them.
- Pull never overwrites or deletes a row that has a local change waiting to be pushed.

## Sign-in
- Device setup (once, needs internet): caregiver signs in -> picks/creates the patient -> device remembers the patient.
  The caregiver token is dropped right away; it never stays on the patient's phone.
- Daily: the patient enters a PIN. Online: the server checks it. Offline: a salted, iterated HMAC-SHA256 verifier in
  Android secure storage checks it (5 wrong PINs lock it for 15 minutes). This is a convenience lock, not strong
  protection, because a short PIN has a small keyspace.
- While signed in offline there is no server token, so sync waits ("Sign in while online to sync"). Entering the PIN
  once online refreshes the token. Tokens are not stored on disk.

## What is NOT built yet
Games and their UI (Stage 6), reminder/memory/family screens, emergency button, notifications and face recognition
(Stage 7), voice and Hindi strings (Stage 8-9), language preference sync, push notifications. The Games, Memories
and Progress tabs are honest placeholders that say so.

## Verification status
This code was written without a Flutter SDK available. It has NOT been compiled, analysed or run, and the tests have
NOT been executed. Run `flutter analyze` and `flutter test` (see mobile_app/README.md) and fix what they report
before relying on it.
