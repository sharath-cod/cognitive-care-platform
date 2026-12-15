# Caregiver dashboard (Stage 10)

React 18 + TypeScript + Vite. Talks only to the backend REST API. Built and tested for real in this stage.

## Screens (all use real API data)
| Required feature | Where |
|---|---|
| Caregiver login (and sign-up) | `/login` |
| Patient list, add patient (with consent), link by pairing code | `/patients` |
| Patient profile, caregivers, pairing code, PIN reset, activity log | `/patients/:id` |
| Game activity | `…/activity` (table, filter by game) |
| Weekly and monthly progress, performance trends | `…/progress` (7/30/90 days, weekly bars, per-game table, accuracy-over-time chart; every chart has a data table) |
| Reminder management | `…/reminders` (create, edit, delete, repeat) |
| Family memory management | `…/memories` (family members and memories) |
| Emergency alerts | `/alerts`, a per-patient tab, and a red banner on every page (checked every 30 s) |
| Consent management | `…/consent` (current choice, grant/withdraw, history) |
| Activity reports | `…/reports` (non-diagnostic assessment, clinician review workflow, clinician report with print/download) |
| Language preferences | `…/settings` (and the language support status table) |
| Patient-level access restrictions | enforced by the server; a 403 shows an access-denied page with no patient data |

## Security design
- The sign-in token is kept in `sessionStorage` (cleared when the tab closes), never `localStorage`, and expires with the
  server token. Any 401 from the API signs the caregiver out.
- Access control is enforced by the backend. The dashboard never decides who may see what; it only shows the server's answer.
- Destructive actions use a two-step confirm. The activity assessment is labelled as not a diagnosis everywhere, and tests
  check that no condition names or alarming words appear.
- nginx (Docker) serves the built app and proxies `/api` to the backend, so the browser uses one origin (no CORS) and the
  site is ready to sit behind HTTPS. Security headers (CSP, frame, sniffing, referrer) are on every location.

## Run
    # development (backend on :8000)
    cd caregiver_dashboard && npm install && npm run dev        # http://localhost:5173, /api is proxied
    # unit tests (41) and type check
    npm test && npm run typecheck
    # real-backend integration tests (17): starts PostgreSQL + the backend, drives the real UI
    bash scripts/run_dashboard_integration.sh
    # production build and Docker
    npm run build        # tsc + vite build -> dist/
    docker compose up --build        # dashboard on http://localhost:5173

## Verified in this stage (actually run)
- `tsc --noEmit` clean; production build succeeds (code-split: app 52 kB, react 165 kB, charts 397 kB).
- 41 unit tests: API client (token, errors, network failure, 401), formatting, every screen with a fake API (sign-in
  validation, route protection, access-denied page, forms and their payloads, two-step deletes, consent, alerts, language
  rules, assessment wording, review workflow, clinician report, session expiry).
- 17 integration tests with NO mocks: the real UI against the real FastAPI backend on PostgreSQL. They cover sign-in,
  per-caregiver patient lists, a second caregiver being refused (UI and API), consent withdrawal removing access at once,
  50 real sessions pushed through the sync endpoint showing in activity/progress, reminder/family/memory CRUD checked on the
  server, language rules, an emergency alert reaching the banner and being marked read, assessments (stable history = no
  change; a real 14-day drop = flagged; no consent = refused), the clinician report, and the audit trail.
- The same 17 integration tests also pass THROUGH nginx using the real `nginx.conf`, plus checks of SPA routing, the API
  proxy, caching and the security headers on every location.
- Bugs found by these tests and fixed: the language form could be saved before the patient's current settings had
  loaded (defaults could overwrite them); nginx dropped the security headers on the main page.

## Not verified / limitations
- No real browser was available: layout, colours, keyboard use, print output and the Content-Security-Policy in a real
  browser are untested, and no automated accessibility audit (axe/Lighthouse) was run. Labels, roles and focus styles are
  written with accessibility in mind but that is not proof.
- The Docker image build and `docker compose up` were not run (no Docker). The nginx config was tested with a local nginx.
- Alerts are polled every 30 s, not pushed; there is no email/SMS/push notification, so a caregiver must have the
  dashboard open. Do not rely on it for emergencies.
- Photos are not shown (they stay on the patient's phone). No password reset, email verification or two-factor sign-in.
  Clinician names on reviews are self-reported. English only.
- Performance with very large histories (thousands of sessions) has not been measured.
