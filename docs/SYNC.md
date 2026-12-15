# Offline Sync Protocol (backend side, Stage 4)

The patient app keeps working offline and queues changes locally. When connectivity returns it
calls `POST /sync/push` then `GET /sync/pull`. Only a PATIENT token may use these endpoints.

## Push: `POST /sync/push`
```json
{"device_uuid": "phone-1", "platform": "android", "app_version": "1.0",
 "operations": [{"client_op_id": "uuid-or-ulid", "entity_type": "reminder", "op": "upsert",
                 "entity_id": "<client-generated uuid>", "client_modified_at": "2026-12-01T10:00:00+05:30",
                 "data": {"kind": "meal", "title": "Lunch", "scheduled_at": "..."}}]}
```
Entity types: `game_session` (optionally with nested `result`), `reminder`, `memory_record`,
`family_member`, `language_preference` (entity_id must equal the patient id). Max 200 operations per request.

Each operation gets its own result (a bad operation never blocks the others):
| status | meaning | client action |
|---|---|---|
| `applied` | stored | mark synced |
| `duplicate` | this `client_op_id` (or the same game session) was already processed; `original_status` says how | mark synced |
| `conflict` | server copy is newer; not applied; `server_state` holds the server version | replace local copy with `server_state` |
| `rejected` | invalid or not allowed; `error.code` explains | do NOT retry unchanged; surface to the user/developer. Local data is kept |

## Duplicate prevention
`(device, client_op_id)` is unique in `sync_records`, so retrying a whole batch after a dropped
connection is safe. Game sessions and results are also idempotent by session id (first write wins).

## Conflict resolution
- **Game sessions/results**: immutable. First write wins; later copies are acknowledged as duplicates.
- **Reminders, memories, family members, language preference**: last-writer-wins by timestamp.
  The change is applied only if `client_modified_at` is not older than the server row's `updated_at`.
  A client that omits `client_modified_at` is treated as "now" (it always wins), so apps SHOULD send it.
- **Deletes** are soft (tombstones with `deleted_at`). A delete older than the server's last edit loses.
  A newer write to a deleted record brings it back.
- Caveat: LWW trusts the phone's clock. A wrong device clock can win or lose conflicts unfairly.
  A server-assigned version counter would be more robust (future improvement).

## Pull: `GET /sync/pull?device_uuid=...&since=<ISO, optional>`
Returns changed reminders, memory_records, family_members (including tombstones) and the language
preference, plus `next_since`. Store `next_since` and send it as `since` next time. `next_since` is
5 seconds behind the server time on purpose, so rows committed at nearly the same moment are not
missed; the client therefore upserts by id and may receive a row twice. Max 1000 rows per type per
call; if `truncated` is true, call again.

## Local data safety (client rules)
Never delete local data because a push failed or a record was rejected. Mark records as
local-only / pending / synced / conflict so the UI can show what is server-confirmed.

## Not implemented yet
- Photo/media upload: `media_uri` and `photo_uri` are opaque references. There is no file upload
  service, so images exist only on the device that created them.
- Sync of reminders "completed/taken" events and caregiver-side push notifications (FCM).
