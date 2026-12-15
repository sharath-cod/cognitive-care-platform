# Deployment guide

> This guide describes a safe way to deploy. **None of it has been run in Docker or on a real server by the author.**
> Do not put real patient data on this system until the legal, security and clinical items in
> [PRIVACY_AND_ETHICS.md](PRIVACY_AND_ETHICS.md) and [FINAL_REPORT.md](FINAL_REPORT.md) are resolved.

## 1. What runs
`docker-compose.yml` starts three containers: `db` (PostgreSQL 16, data in the named volume `pgdata`), `backend`
(FastAPI; runs `alembic upgrade head` on every start) and `dashboard` (nginx serving the built dashboard and proxying
`/api/` to the backend). Health checks exist for `db` and `backend`.

## 2. Production checklist
**Secrets and configuration**
- [ ] `ENVIRONMENT=production` (the app then refuses placeholder or short secrets).
- [ ] `JWT_SECRET` and `HASH_PEPPER`: random, 32+ characters, different from each other, stored in a secret manager. Back up `HASH_PEPPER` with the database: without it nobody can sign in.
- [ ] A strong `POSTGRES_PASSWORD`, matching `DATABASE_URL`.
- [ ] `CORS_ORIGINS` set to your real dashboard origin only (the proxy makes same-origin calls, so CORS is rarely needed).
- [ ] `.env` is never committed.

**Network**
- [ ] Terminate TLS in front of the stack (a reverse proxy such as Caddy or nginx with a certificate). Redirect HTTP to HTTPS and add `Strict-Transport-Security`.
- [ ] Publish only the proxy (443). Do not publish PostgreSQL. Remove the `ports:` for `backend` and map the dashboard to the proxy's upstream only.
- [ ] Firewall everything else.
- [ ] The Android app must use an `https://` `API_BASE_URL` and the `usesCleartextTraffic` attribute added by `scripts/patch_android.py` must be **removed** for release builds.

**Data**
- [ ] Host in an Indian region if you rely on data staying in India (check the DPDP cross-border rules).
- [ ] Encrypt the disk/volume that holds `pgdata` (the application does not encrypt data at rest).
- [ ] Automated backups, and a tested restore (see section 4).
- [ ] Decide a retention period and a routine to delete old data (not automated yet); define what happens when a patient asks for erasure (endpoint `POST /patients/{id}/erase` exists; backups need their own expiry).

**Operations**
- [ ] The built-in rate limiter is per process and in memory. With more than one backend instance, put a shared limiter (for example Redis) or rate limits at the proxy.
- [ ] Logs are JSON on stdout with a request id: ship them somewhere and do not keep personal data in them longer than needed.
- [ ] Monitor `/health` (alive) and `/ready` (database reachable), disk space and backup success.
- [ ] A named person responsible for incidents, and a data-breach procedure (the Act requires informing the Data Protection Board and affected people; this project has no such procedure yet).

## 3. Start, update, stop
```bash
docker compose up -d --build          # start / update (migrations run automatically)
docker compose ps                     # state and health
docker compose logs -f backend
docker compose down                   # stop, keep data
```
Update procedure: take a backup -> `git pull` -> `docker compose up -d --build` -> check `/ready` and sign in. Migrations are
forward-only in production; keep the backup until you are sure.

## 4. Backup and restore (PostgreSQL)
```bash
# backup (run from cron, copy the file off the machine, encrypt it)
docker compose exec -T db pg_dump -U "$POSTGRES_USER" "$POSTGRES_DB" | gzip > backup-$(date +%F).sql.gz
# restore into a fresh database
gunzip -c backup-2027-01-01.sql.gz | docker compose exec -T db psql -U "$POSTGRES_USER" "$POSTGRES_DB"
```
Test a restore on a spare machine before you rely on it. Erased patients reappear if you restore an old backup: keep a note
of erasures and re-apply them after a restore.

## 5. Android release
1. `bash scripts/bootstrap_mobile.sh`, then remove `android:usesCleartextTraffic="true"` from the manifest.
2. Set the HTTPS address: `flutter build apk --release --dart-define=API_BASE_URL=https://your-domain`.
3. Create a signing key and configure `android/app/build.gradle(.kts)` for release signing (never commit the key).
4. Install by file for a pilot, or publish through a store (a health-related app may need extra declarations).
5. Test on real phones first: notifications after reboot, exact alarms, offline start, sync, emergency call buttons.

## 6. Known deployment limits
Single backend instance only (rate limiter), no high-availability database, no push or SMS alerts (caregivers see alerts
only when the dashboard is open), no automatic data retention, no monitoring stack included.
