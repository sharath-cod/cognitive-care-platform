# Database ER Diagram (PostgreSQL; offline mobile mirrors a subset in SQLite)

```mermaid
erDiagram
    users ||--o| patients : "has profile"
    users ||--o| caregivers : "has profile"
    patients ||--o{ patient_caregiver_links : ""
    caregivers ||--o{ patient_caregiver_links : ""
    patients ||--o{ pairing_codes : "issues"
    caregivers ||--o{ pairing_codes : "redeems"
    patients ||--o{ consent_records : ""
    patients ||--o{ devices : ""
    patients ||--o{ game_sessions : ""
    game_catalogue ||--o{ game_sessions : ""
    game_sessions ||--o| game_results : ""
    patients ||--o{ memory_records : ""
    patients ||--o{ family_members : ""
    consent_records ||--o{ family_members : "face consent"
    patients ||--o{ reminders : ""
    users ||--o{ notifications : "receives"
    patients ||--o{ cognitive_assessments : ""
    patients ||--o{ progress_history : ""
    game_catalogue ||--o{ progress_history : ""
    patients ||--o| language_preferences : ""
    devices ||--o{ sync_records : ""
    users ||--o{ audit_logs : "acts"
```

Design notes
- UUID primary keys so offline clients can create records before syncing.
- Pairing codes are stored hashed. Consent is append-only (withdrawal = new row).
- `cognitive_assessments.is_diagnostic` is locked to FALSE by a CHECK constraint.
- No face embeddings, raw GPS history or government IDs are stored. Birth year only.
- `sync_records(device_id, client_op_id)` is unique to prevent duplicate application.

## Columns added after the first migration
- `reminders`, `memory_records`, `family_members`: `deleted_at` (migration 0002). Deletes are soft so phones can learn about them on the next sync (tombstones).
- `cognitive_assessments`: `review_requested_at`, `reviewed_at`, `reviewed_by_name` (self-reported, not verified), `review_note` (migration 0003).

## Erasure
Deleting a patient deletes their `users` row; foreign keys cascade to the `patients` row and everything linked to it
(sessions, results, reminders, memories, family members, consents, devices, sync records, notifications, assessments, pairing
codes, progress, language preferences). `audit_logs` rows are kept with `patient_id` and `actor_user_id` set to NULL, so there is
still a record that an erasure took place, without a name or health data. This is tested on PostgreSQL.

## Migrations
`alembic upgrade head` creates all 19 tables (versions 0001, 0002, 0003). Upgrade, downgrade and a model-drift check were run on
PostgreSQL; the upgrade also reaches version 0003 on SQLite.
