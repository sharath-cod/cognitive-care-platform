# System architecture

## 1. Context
```mermaid
flowchart LR
  P["Patient<br/>(Android app)"]
  C["Caregiver<br/>(web dashboard)"]
  K["Clinician<br/>(reads a shared report)"]
  S["Cognitive Care server<br/>(FastAPI + PostgreSQL)"]
  P <-->|"sync when online"| S
  C <-->|"HTTPS, signed in"| S
  C -->|"prints or sends report"| K
  P -. "emergency alert" .-> S
  S -. "in-app alert" .-> C
```
The patient app works fully offline; the server is only needed to share data with caregivers.

## 2. Components
```mermaid
flowchart TB
  subgraph Phone["Android phone (Flutter)"]
    UI["Screens: home, games, reminders,<br/>memories, emergency, consent, settings, voice"]
    ENG["Game engine + adaptive difficulty<br/>(pure Dart)"]
    REPO["Repository<br/>(local write + queue in one transaction)"]
    SQL[("SQLite per patient")]
    SYNC["SyncService<br/>(push, pull, backoff, conflicts)"]
    NOTIF["Local notifications"]
    SPEECH["Platform speech (experimental)"]
    UI --> ENG
    UI --> REPO --> SQL
    SYNC <--> SQL
    UI --> NOTIF
    UI --> SPEECH
  end
  subgraph Server["Server (Docker)"]
    NGINX["nginx: static dashboard + /api proxy"]
    API["FastAPI: auth, pairing, consent, games,<br/>sync, alerts, assessments, data rights"]
    AI["Assessment baseline<br/>(rule-based, backend/app/ai)"]
    PG[("PostgreSQL")]
    NGINX --> API --> PG
    API --> AI
  end
  DASH["React dashboard (browser)"] --> NGINX
  SYNC <-->|"HTTPS /sync/push, /sync/pull"| API
```

## 3. Offline-first data flow
```mermaid
sequenceDiagram
  participant U as Patient
  participant A as App (SQLite + queue)
  participant S as Server
  U->>A: plays a game / edits a reminder
  A->>A: save row + queue entry (one transaction)
  Note over A: works with no internet
  A-->>S: push queued changes (same op id on retry)
  alt no connection
    A->>A: keep data, retry later (5 s, 10 s ... max 15 min)
  else server answers
    S-->>A: applied / duplicate / conflict (server copy) / rejected
    A->>A: mark synced, adopt server copy, or flag rejected (data kept)
  end
  A->>S: pull changes since cursor
  S-->>A: caregiver edits, deletions (tombstones), caregiver phone numbers
```
Rules: local data is never deleted because a sync failed; a pull never overwrites a change that is still waiting to be sent;
last writer wins by timestamp (so a wrong phone clock can win or lose unfairly). Full protocol: [SYNC.md](SYNC.md).

## 4. Pairing and access
```mermaid
sequenceDiagram
  participant Cg as Caregiver A (creator)
  participant S as Server
  participant Cb as Caregiver B
  Cg->>S: create patient (patient consent to share is required)
  S-->>Cg: patient id (A is main caregiver)
  Cg->>S: create pairing code
  S-->>Cg: one-time code (stored hashed, 15 min)
  Cg-->>Cb: tells the code (outside the system)
  Cb->>S: redeem code (rate limited)
  S->>S: needs patient's current sharing consent
  S-->>Cb: linked
  Note over S: Every patient request checks: active link AND current consent
```

## 5. Consent gates (what the server checks)
```mermaid
flowchart LR
  R["Request about a patient"] --> T{"Who?"}
  T -->|"the patient"| OK["allowed (own data only)"]
  T -->|"a caregiver"| L{"active link?"}
  L -->|no| D["403 (same answer as 'no such patient')"]
  L -->|yes| CS{"patient consent:<br/>caregiver_sharing granted?"}
  CS -->|no| D
  CS -->|yes| OK
  OK --> X{"special action?"}
  X -->|"assessment"| AN{"analytics consent?"}
  X -->|"location in alert"| LO{"location_sharing consent?"}
  X -->|"erase"| PR{"patient or main caregiver<br/>+ typed name?"}
```

## 6. Deployment
```mermaid
flowchart LR
  B["Browser"] -->|HTTPS 443| TLS["TLS reverse proxy<br/>(you provide)"]
  TLS --> N["dashboard container<br/>nginx :80"]
  N -->|"/api/"| API["backend container :8000"]
  API --> DB[("db container PostgreSQL<br/>volume pgdata")]
  Ph["Phone app"] -->|HTTPS| TLS
```
Compose publishes the dashboard on 5173 and the API on 8000 for development. In production publish only the TLS proxy
([DEPLOYMENT.md](DEPLOYMENT.md)).

## 7. Technology choices
| Choice | Reason | Trade-off |
|---|---|---|
| Flutter, Android first | one codebase, affordable phones, offline plugins | iOS untested; plugin behaviour unverified here |
| SQLite on the phone, PostgreSQL on the server | offline-first, normalised server data | two schemas to keep in step (sync tests help) |
| FastAPI + SQLAlchemy + Alembic | typed, documented API (OpenAPI), migrations | in-memory rate limiter (use Redis for several instances) |
| Rule-based assessment | transparent and explainable; no data to train a model | not validated; see the model card |
| React + TypeScript, nginx proxy | one origin (no CORS), static hosting | alerts are polled every 30 s, not pushed |
| UUID ids made on the phone | records can be created offline | none significant |
| scrypt + server pepper, JWT | no extra services | a short PIN is weak if the database leaks; lockout is the real defence |

## 8. Trust boundaries
Phone (trusted by the patient, not by the server) -> server (checks every request) -> database. The dashboard is just another
client: the server, not the dashboard, decides who may see what. Data on the phone is not encrypted by the app (Android
sandbox only); the PIN verifier is in Android secure storage.
