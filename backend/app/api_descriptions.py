"""Human-written descriptions for endpoints that do not carry a docstring. Applied once at startup; the API
documentation (docs/API.md) and /docs are built from them. A test fails if any endpoint has no description."""
D = {
    "POST /auth/caregivers/register": "Create a caregiver account (email, password of at least 10 characters) and sign in.",
    "POST /auth/caregivers/login": "Sign a caregiver in. Repeated failures for the same email are throttled.",
    "POST /auth/patients/login": "Sign a patient in with their 4-6 digit PIN. Five wrong PINs lock the account for 15 minutes.",
    "GET /auth/me": "Who the current token belongs to (name and role).",
    "GET /patients": "Patients the caller may see: themselves (patient) or linked patients who share with caregivers (caregiver).",
    "POST /patients": "Create a patient profile (caregivers only). Requires the patient's consent to share with caregivers; the creator becomes the main caregiver.",
    "GET /patients/{patient_id}": "Read one patient's profile.",
    "PATCH /patients/{patient_id}": "Change a patient's name, birth year or primary language.",
    "PUT /patients/{patient_id}/pin": "Change the patient's PIN. The patient must give the current PIN; an authorised caregiver can reset it. Clears any lockout.",
    "GET /patients/{patient_id}/caregivers": "Caregivers linked to the patient. Phone numbers are shown only to the patient.",
    "DELETE /patients/{patient_id}/caregivers/{caregiver_id}": "Remove a caregiver's access. The patient, the main caregiver, or the caregiver themselves may do this.",
    "GET /patients/{patient_id}/audit-logs": "Recent audit entries for the patient (actions and times; never secrets).",
    "POST /patients/{patient_id}/pairing-codes": "Create a one-time pairing code (valid 15 minutes) so another caregiver can link to the patient. Replaces any earlier unused code.",
    "DELETE /patients/{patient_id}/pairing-codes/{code_id}": "Cancel an unused pairing code.",
    "POST /pairing/redeem": "Redeem a pairing code to link the signed-in caregiver to a patient. Needs the patient's sharing consent.",
    "GET /patients/{patient_id}/consents": "Current consent per purpose plus the full history.",
    "GET /games": "The game catalogue (seven games, levels 1-5).",
    "POST /patients/{patient_id}/game-sessions": "Start (or re-send) a game session. Idempotent for a client-supplied id. Patient only.",
    "GET /patients/{patient_id}/game-sessions": "Game sessions with their results, newest first. Optional filter by game.",
    "GET /patients/{patient_id}/progress": "Daily progress per game (finished games only), optionally between two dates.",
    "GET /patients/{patient_id}/reminders": "List reminders (deleted ones are hidden).",
    "POST /patients/{patient_id}/reminders": "Create a reminder (medicine, appointment, meal, event or custom) with an optional repeat rule.",
    "GET /patients/{patient_id}/reminders/{item_id}": "Read one reminder.",
    "PUT /patients/{patient_id}/reminders/{item_id}": "Replace a reminder's fields.",
    "DELETE /patients/{patient_id}/reminders/{item_id}": "Delete a reminder (soft delete, so phones learn about it on the next sync).",
    "GET /patients/{patient_id}/memories": "List memory records.",
    "POST /patients/{patient_id}/memories": "Create a memory record (title, description, date; media references are text only).",
    "GET /patients/{patient_id}/memories/{item_id}": "Read one memory record.",
    "PUT /patients/{patient_id}/memories/{item_id}": "Replace a memory record's fields.",
    "DELETE /patients/{patient_id}/memories/{item_id}": "Delete a memory record (soft delete).",
    "GET /patients/{patient_id}/family-members": "List family members.",
    "POST /patients/{patient_id}/family-members": "Add a family member (name, relationship, description).",
    "GET /patients/{patient_id}/family-members/{item_id}": "Read one family member.",
    "PUT /patients/{patient_id}/family-members/{item_id}": "Replace a family member's fields.",
    "DELETE /patients/{patient_id}/family-members/{item_id}": "Remove a family member (soft delete).",
    "GET /patients/{patient_id}/language-preferences": "Screen language, text size and contrast, and the speech languages (none can be enabled yet).",
    "PUT /patients/{patient_id}/language-preferences": "Set language preferences. Interface languages must be in progress or tested; speech languages must be tested.",
    "GET /patients/{patient_id}/devices": "Phones that have synced for this patient and when they were last seen.",
    "GET /notifications": "The signed-in user's alerts, newest first. Optional unread-only filter.",
    "POST /notifications/{notification_id}/read": "Mark one of the user's alerts as read.",
    "POST /sync/push": "Phone to server: up to 200 queued changes. Each gets its own result (applied, duplicate, conflict, rejected). Patient token only. See docs/SYNC.md.",
    "GET /sync/pull": "Server to phone: changes since a cursor, deletions as tombstones, and the caregivers' contact details. Patient token only.",
    "POST /patients/{patient_id}/assessments": "Run a non-diagnostic activity assessment. Caregivers only; needs the patient's analytics consent.",
    "GET /patients/{patient_id}/assessments": "Stored assessments, newest first. Caregivers only.",
    "GET /patients/{patient_id}/assessments/{assessment_id}": "One stored assessment with its indicators, caveats and disclaimer. Caregivers only.",
    "POST /patients/{patient_id}/assessments/{assessment_id}/request-review": "Mark an assessment as needing clinician review (idempotent).",
    "GET /patients/{patient_id}/export": "Everything the server holds about the patient, as JSON. Secrets are never included.",
}


def apply_descriptions(router) -> None:  # an APIRouter (routes carry their full path, prefix included)
    for route in router.routes:
        methods = getattr(route, "methods", None)
        path = getattr(route, "path", None)
        if not methods or path is None or getattr(route, "description", None):
            continue
        for m in methods - {"HEAD", "OPTIONS"}:
            text = D.get(f"{m} {path}")
            if text:
                route.description = text
