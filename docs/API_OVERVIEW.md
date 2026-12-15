# API Overview (v0.8.0)
Interactive docs: `/docs` (Swagger) and `/openapi.json`. All errors use
`{"error": {"code", "message", "details", "request_id"}}`.

| Area | Endpoints |
|---|---|
| Health | `GET /health`, `GET /ready` |
| Auth | `POST /auth/caregivers/register`, `/auth/caregivers/login`, `/auth/patients/login`; `GET /auth/me` |
| Patients | `POST/GET /patients`; `GET/PATCH /patients/{id}`; `PUT /patients/{id}/pin`; `GET /patients/{id}/caregivers`; `DELETE /patients/{id}/caregivers/{cg}`; `GET /patients/{id}/audit-logs`; `GET /patients/{id}/devices` |
| Pairing | `POST /patients/{id}/pairing-codes`; `DELETE .../{code_id}`; `POST /pairing/redeem` |
| Consent | `POST/GET /patients/{id}/consents` |
| Games | `GET /games`; `POST/GET /patients/{id}/game-sessions`; `POST .../{sid}/result` |
| Progress | `GET /patients/{id}/progress`; `GET /patients/{id}/reports/summary` |
| Memory | CRUD `/patients/{id}/reminders`, `/memories`, `/family-members` |
| Language | `GET /languages`; `GET/PUT /patients/{id}/language-preferences` |
| Safety | `POST /patients/{id}/emergency-alerts`; `GET /notifications`; `POST /notifications/{id}/read` |
| Sync | `POST /sync/push`; `GET /sync/pull` (see SYNC.md) |
| Assessments (caregivers only) | `POST/GET /patients/{id}/assessments`; `GET .../{aid}`; `POST .../{aid}/request-review`; `POST .../{aid}/review`; `GET .../{aid}/clinician-report` (see AI_ASSESSMENT.md) |

Roles: patients act on their own record; caregivers need an active link plus current
`caregiver_sharing` consent. Only patients can write game activity, raise emergency alerts and sync.
Reminders, memories and family members can be managed by the patient or an authorized caregiver.

## Behaviour worth knowing
- Face recognition: the API only stores a reference to a granted `face_recognition` consent on a
  family member. No face embeddings are stored or computed here.
- Language capabilities (interface / speech recognition / speech synthesis) are separate; speech
  languages can only be enabled once marked `tested` in `app/languages.py`. None are tested yet.
- Emergency alerts notify linked caregivers in-app. They do not call emergency services or send push/SMS.
- Reports are descriptive activity summaries, never diagnoses.
