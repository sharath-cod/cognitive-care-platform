# API reference

Generated from the application by `scripts/generate_api_docs.py` (version 1.0.0). Machine-readable version: [openapi.json](openapi.json). A running server also serves `/docs` (Swagger) and `/redoc`.

## Conventions

- Authentication: `Authorization: Bearer <token>` from the sign-in calls. A *signed in* call without a valid token returns 401.
- Errors always look like `{"error": {"code", "message", "details", "request_id"}}`. The `X-Request-ID` response header carries the same id as the logs and audit entries.
- Authorization failures return 403 with the same message whether or not the patient exists (no information leak).
- Rate limit: 120 requests per minute per address (configurable); sign-in, PIN and pairing have stricter limits. Limited calls get 429 with `Retry-After`.
- Dates are ISO 8601 with a time zone. A `?` after a field name means it is optional.

## health

Liveness and readiness. No sign-in.

| Method | Path | What it does | Sign-in | Body | Success |
|---|---|---|---|---|---|
| GET | `/health` | Liveness: process is up. | no |  | 200 |
| GET | `/ready` | Readiness: database reachable. | no |  | 200 |

## auth

Caregivers sign in with email and password; patients with a 4-6 digit PIN. Both return a bearer token.

| Method | Path | What it does | Sign-in | Body | Success |
|---|---|---|---|---|---|
| POST | `/auth/caregivers/login` | Sign a caregiver in. | no | `email`, `password` | 200 |
| POST | `/auth/caregivers/register` | Create a caregiver account (email, password of at least 10 characters) and sign in. | no | `email`, `password`, `display_name`, `phone`?, `organisation`? | 201 |
| GET | `/auth/me` | Who the current token belongs to (name and role). | yes |  | 200 |
| POST | `/auth/patients/login` | Sign a patient in with their 4-6 digit PIN. | no | `patient_id`, `pin` | 200 |

## patients

A patient sees only their own record. A caregiver needs an active link AND the patient's current `caregiver_sharing` consent.

| Method | Path | What it does | Sign-in | Body | Success |
|---|---|---|---|---|---|
| GET | `/patients` | Patients the caller may see: themselves (patient) or linked patients who share with caregivers (caregiver). | yes |  | 200 |
| POST | `/patients` | Create a patient profile (caregivers only). | yes | `preferred_name`, `birth_year`?, `pin`, `primary_language`?, `caregiver_sharing_consent`, `policy_version` | 201 |
| GET | `/patients/{patient_id}` | Read one patient's profile. | yes |  | 200 |
| PATCH | `/patients/{patient_id}` | Change a patient's name, birth year or primary language. | yes | `preferred_name`?, `birth_year`?, `primary_language`? | 200 |
| GET | `/patients/{patient_id}/audit-logs` | Recent audit entries for the patient (actions and times; never secrets). | yes |  | 200 |
| GET | `/patients/{patient_id}/caregivers` | Caregivers linked to the patient. | yes |  | 200 |
| DELETE | `/patients/{patient_id}/caregivers/{caregiver_id}` | Remove a caregiver's access. | yes |  | 204 |
| PUT | `/patients/{patient_id}/pin` | Change the patient's PIN. | yes | `new_pin`, `current_pin`? | 204 |

## pairing

Codes are random, stored hashed, valid once and expire after 15 minutes. Redeeming is limited to 5 failures per 10 minutes.

| Method | Path | What it does | Sign-in | Body | Success |
|---|---|---|---|---|---|
| POST | `/pairing/redeem` | Redeem a pairing code to link the signed-in caregiver to a patient. | yes | `code` | 200 |
| POST | `/patients/{patient_id}/pairing-codes` | Create a one-time pairing code (valid 15 minutes) so another caregiver can link to the patient. | yes |  | 201 |
| DELETE | `/patients/{patient_id}/pairing-codes/{code_id}` | Cancel an unused pairing code. | yes |  | 204 |

## consent

Append-only. Withdrawing caregiver sharing removes caregiver access at once; only the patient can restore it.

| Method | Path | What it does | Sign-in | Body | Success |
|---|---|---|---|---|---|
| GET | `/patients/{patient_id}/consents` | Current consent per purpose plus the full history. | yes |  | 200 |
| POST | `/patients/{patient_id}/consents` | Append-only. | yes | `purpose`, `granted`, `policy_version` | 201 |

## games

Only the patient records game activity. Caregivers read it.

| Method | Path | What it does | Sign-in | Body | Success |
|---|---|---|---|---|---|
| GET | `/games` | The game catalogue (seven games, levels 1-5). | yes |  | 200 |
| GET | `/patients/{patient_id}/game-sessions` | Game sessions with their results, newest first. | yes |  | 200 |
| POST | `/patients/{patient_id}/game-sessions` | Start (or re-send) a game session. | yes | `id`?, `game_code`, `difficulty`, `started_at`, `device_uuid`? | 201 |
| POST | `/patients/{patient_id}/game-sessions/{session_id}/result` | Idempotent: a second submission returns the stored first result unchanged. | yes | `score`, `accuracy`, `avg_response_ms`?, `error_count`?, `completed`?, `ended_at`?, `metrics`? | 200 |
| GET | `/patients/{patient_id}/progress` | Daily progress per game (finished games only), optionally between two dates. | yes |  | 200 |
| GET | `/patients/{patient_id}/reports/summary` | Activity summary for caregivers. | yes |  | 200 |

## reminders

Patient or an authorised caregiver. Deletes are soft (tombstones) so phones learn about them.

| Method | Path | What it does | Sign-in | Body | Success |
|---|---|---|---|---|---|
| GET | `/patients/{patient_id}/reminders` | List reminders (deleted ones are hidden). | yes |  | 200 |
| POST | `/patients/{patient_id}/reminders` | Create a reminder (medicine, appointment, meal, event or custom) with an optional repeat rule. | yes | `id`?, `kind`, `title`, `notes`?, `scheduled_at`, `recurrence_rule`?, `is_active`? | 201 |
| DELETE | `/patients/{patient_id}/reminders/{item_id}` | Delete a reminder (soft delete, so phones learn about it on the next sync). | yes |  | 204 |
| GET | `/patients/{patient_id}/reminders/{item_id}` | Read one reminder. | yes |  | 200 |
| PUT | `/patients/{patient_id}/reminders/{item_id}` | Replace a reminder's fields. | yes | `id`?, `kind`, `title`, `notes`?, `scheduled_at`, `recurrence_rule`?, `is_active`? | 200 |

## memories

Patient or an authorised caregiver.

| Method | Path | What it does | Sign-in | Body | Success |
|---|---|---|---|---|---|
| GET | `/patients/{patient_id}/memories` | List memory records. | yes |  | 200 |
| POST | `/patients/{patient_id}/memories` | Create a memory record (title, description, date; media references are text only). | yes | `id`?, `title`, `description`?, `media_uri`?, `occurred_on`? | 201 |
| DELETE | `/patients/{patient_id}/memories/{item_id}` | Delete a memory record (soft delete). | yes |  | 204 |
| GET | `/patients/{patient_id}/memories/{item_id}` | Read one memory record. | yes |  | 200 |
| PUT | `/patients/{patient_id}/memories/{item_id}` | Replace a memory record's fields. | yes | `id`?, `title`, `description`?, `media_uri`?, `occurred_on`? | 200 |

## family-members

Patient or an authorised caregiver. A face-consent reference must point to a granted face_recognition consent.

| Method | Path | What it does | Sign-in | Body | Success |
|---|---|---|---|---|---|
| GET | `/patients/{patient_id}/family-members` | List family members. | yes |  | 200 |
| POST | `/patients/{patient_id}/family-members` | Add a family member (name, relationship, description). | yes | `id`?, `name`, `relationship_label`, `description`?, `photo_uri`?, `face_consent_id`? | 201 |
| DELETE | `/patients/{patient_id}/family-members/{item_id}` | Remove a family member (soft delete). | yes |  | 204 |
| GET | `/patients/{patient_id}/family-members/{item_id}` | Read one family member. | yes |  | 200 |
| PUT | `/patients/{patient_id}/family-members/{item_id}` | Replace a family member's fields. | yes | `id`?, `name`, `relationship_label`, `description`?, `photo_uri`?, `face_consent_id`? | 200 |

## language

Speech languages can only be set once a language has been marked tested (none yet).

| Method | Path | What it does | Sign-in | Body | Success |
|---|---|---|---|---|---|
| GET | `/languages` | Public registry with separate status per capability. | no |  | 200 |
| GET | `/patients/{patient_id}/devices` | Phones that have synced for this patient and when they were last seen. | yes |  | 200 |
| GET | `/patients/{patient_id}/language-preferences` | Screen language, text size and contrast, and the speech languages (none can be enabled yet). | yes |  | 200 |
| PUT | `/patients/{patient_id}/language-preferences` | Set language preferences. | yes | `interface_language`, `speech_recognition_language`?, `tts_language`?, `font_scale`?, `high_contrast`? | 200 |

## notifications

In-app alerts. The emergency alert does not contact the emergency services.

| Method | Path | What it does | Sign-in | Body | Success |
|---|---|---|---|---|---|
| GET | `/notifications` | The signed-in user's alerts, newest first. | yes |  | 200 |
| POST | `/notifications/{notification_id}/read` | Mark one of the user's alerts as read. | yes |  | 200 |
| POST | `/patients/{patient_id}/emergency-alerts` | Patient presses the emergency button. | yes | `message`?, `latitude`?, `longitude`? | 200 |

## sync

Patient token only. See docs/SYNC.md for the protocol.

| Method | Path | What it does | Sign-in | Body | Success |
|---|---|---|---|---|---|
| GET | `/sync/pull` | Server to phone: changes since a cursor, deletions as tombstones, and the caregivers' contact details. | yes |  | 200 |
| POST | `/sync/push` | Phone to server: up to 200 queued changes. | yes | `device_uuid`, `platform`?, `app_version`?, `operations` | 200 |

## assessments

Caregivers only; needs the patient's `analytics` consent. Not a diagnosis. See docs/AI_ASSESSMENT.md.

| Method | Path | What it does | Sign-in | Body | Success |
|---|---|---|---|---|---|
| GET | `/patients/{patient_id}/assessments` | Stored assessments, newest first. | yes |  | 200 |
| POST | `/patients/{patient_id}/assessments` | Run a non-diagnostic activity assessment. | yes | `as_of`? | 201 |
| GET | `/patients/{patient_id}/assessments/{assessment_id}` | One stored assessment with its indicators, caveats and disclaimer. | yes |  | 200 |
| GET | `/patients/{patient_id}/assessments/{assessment_id}/clinician-report` | A plain, shareable summary for a clinician: the same numbers plus a week-by-week table of the activity. | yes |  | 200 |
| POST | `/patients/{patient_id}/assessments/{assessment_id}/request-review` | Mark an assessment as needing clinician review (idempotent). | yes | `note`? | 200 |
| POST | `/patients/{patient_id}/assessments/{assessment_id}/review` | Records that a clinician looked at this. | yes | `reviewer_name`, `note` | 200 |

## data-rights

Export: patient or an authorised caregiver. Erase: the patient or the main caregiver, after typing the patient's name.

| Method | Path | What it does | Sign-in | Body | Success |
|---|---|---|---|---|---|
| POST | `/patients/{patient_id}/erase` | Permanently deletes the patient and everything linked to them. | yes | `confirm_name` | 200 |
| GET | `/patients/{patient_id}/export` | Everything the server holds about the patient, as JSON. | yes |  | 200 |
