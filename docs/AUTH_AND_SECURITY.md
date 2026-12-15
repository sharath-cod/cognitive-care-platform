# Authentication, Pairing, Consent, Audit (Stage 3)

## Accounts
- **Caregiver**: email + password (min 10 chars). scrypt with per-user salt and a server-side pepper.
- **Patient**: 4-6 digit PIN, same hashing. Patients are created by a caregiver, who must record the
  patient's `caregiver_sharing` consent at creation (recorded as made on the patient's behalf).
- **Sessions**: stateless signed JWT (HS256). Caregiver 60 min, patient 8 h (configurable).
  Every request re-checks the user is active and the role matches. There is no server-side token
  revocation list yet; deactivating a user is the revocation mechanism.

## Brute-force protection
| Target | Rule | Storage |
|---|---|---|
| Patient PIN | 5 wrong PINs lock for 15 min (correct PIN refused while locked) | DB columns |
| Caregiver login | 10 failures per email in 15 min -> 429 | audit log (email stored only as SHA-256) |
| Pairing redeem | 5 failures per caregiver in 10 min -> 429 | audit log |
| Everything | 120 req/min per IP | in-memory (per process) |

Trade-off: throttling by email lets an attacker lock a caregiver out temporarily. Accepted for now.
A 4-6 digit PIN cannot resist offline cracking if the DB AND the pepper leak; lockout and the pepper
are the real protections.

## Pairing codes
8 characters from a 32-letter alphabet without I/O/0/1 (about 40 bits), generated with `secrets`.
Stored only as an HMAC-SHA256 hash. 15 min expiry, single use (atomic UPDATE claim), revocable,
one live code per patient (a new code revokes the old one). All failure reasons return the same message.

## Authorization model
- Patient: only their own record.
- Caregiver: needs an ACTIVE link AND the patient's current `caregiver_sharing` consent.
- Unauthorized and nonexistent patients return the same 403 (no existence leak). Denials are audited.
- Withdrawing `caregiver_sharing` cuts caregiver access immediately; only the patient can re-grant.

## Consent
Append-only table. Withdrawal is a new row with `granted=false`. Purposes: data_sync,
caregiver_sharing, location_sharing, face_recognition, analytics. `policy_version` is recorded.
Consent for location_sharing and face_recognition is stored but not yet enforced by features (later stages).

## Audit log
Records logins (success/failure), PIN failures/lockouts, patient create/update, PIN change, pairing
create/redeem/fail/revoke, link revoke, consent changes, access denials. Never stores PINs,
passwords or raw pairing codes (verified by a test).

## DPDP Act 2023
This stage implements technical building blocks only (consent records, purpose limitation per consent
purpose, audit trail, data minimisation). It does NOT establish compliance. Notice text, retention
limits, erasure/correction workflows, guardian consent rules for persons lacking capacity, and
breach procedures need legal review. See Stage 12.

## Known limitations
- No server-side session revocation or refresh tokens.
- Global rate limiter is in-memory (use Redis for multiple instances).
- No concurrent-redemption stress test (single-use relies on one atomic UPDATE).
- No email verification or password reset yet.
- Guardianship/capacity questions for patient consent are not modelled.
