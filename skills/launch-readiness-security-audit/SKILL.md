---
name: launch-readiness-security-audit
description: >-
  Full-repository cybersecurity and launch-readiness audit for Django and Node.js
  (NestJS, Express, Next.js, Prisma) applications. Activate when the user asks for
  a security audit, launch-readiness report, pre-launch review, or handover check
  to produce a dated, evidence-backed report in reports/.
---

# Launch Readiness & Cybersecurity Audit Skill

Perform a **read-only**, evidence-backed cybersecurity and launch-readiness audit across the target repository, and save a structured report to `reports/Launch_Readiness_Report_<YYYY-MM-DD>.md`.

## Core Rules

1. **Strictly Read-Only (Code, Servers & Cloud):** Do not modify application code, live servers, databases, or AWS/cloud resources during the audit. Only write the final report file under `reports/`.
2. **Ask for Live Inspection Credentials When Needed:** After completing the local codebase audit (or upfront), ask the user if they want to provide **AWS/S3 credentials** and/or **SSH/server credentials** for read-only live infrastructure inspection (DB backups/cron, exposed ports, OS/Postgres patching, S3 public access).
   - If the user provides credentials, run **strictly read-only** inspection commands and **never** print secret keys, passwords, or private key contents in chat or in the report.
   - If the user declines or does not provide live credentials, explicitly list those checks as **Unverified (Requires Live Server/Cloud Access)** in the *"How We Checked & Scope Limits"* section.
3. **Exact Evidence Only:** Every finding must cite exact `file:line` paths, symbol names, command outputs, or observed code/config. Never guess or extrapolate unverified behavior.
4. **Defensive Only:** Report vulnerabilities and concrete fixes; never generate functional exploit scripts or weaponized payloads.
5. **Severity Definitions:**
   - **Critical (Blocker):** Can lose money, leak paid content/PII, allow account takeover or full admin control, or lose data irreversibly.
   - **High (Before Launch):** Serious security or data-integrity flaw that must be fixed before public traffic.
   - **Medium (Within 30 Days):** Hardening, reliability, or operational gap.
   - **Low (Good Practice):** Minor hygiene or cleanup item.

---

## 6-Layer Audit Checklist

### 1. Git, Secrets & Supply Chain
- Check `git status`, `git branch -a --no-merged main`, and recent commit history.
- Check `.gitignore` and `git ls-files` for tracked `.env*`, private keys (`.p8`, `.pem`), credential JSON/docs, or DB backups.
- Search for hardcoded JWT fallback secrets (`|| "..."`, `?? "..."`), hardcoded Redis/DB passwords in `docker-compose*`, or credentials in `scripts/`.
- Check dependencies and `Dockerfile` base images for EOL/vulnerable versions (e.g., outdated Django/Python, vulnerable Next.js) and pruned runtime deps (`devDependencies` used at runtime with `pnpm prune --prod`).
- Check for untrusted third-party scripts in templates/configs (e.g., `polyfill.io`, `/demo` plugin URLs).

### 2. Infrastructure, Docker, Live Servers & S3 (Read-Only)
- **In Repo:** Compare `Dockerfile` `COPY` directives against `.dockerignore` (ensure `.env*`, credentials, `pgbouncer`/backup folders are excluded); verify non-root container user; check `DEBUG` parsing, `ALLOWED_HOSTS`, `CORS`, `helmet`/HSTS, `SECURE_SSL_REDIRECT`, `SESSION_COOKIE_SECURE`, `CSRF_COOKIE_SECURE`, and `httpOnly`/`sameSite` flags.
- **On Live Servers (via SSH, strictly read-only, if credentials provided):**
  - Check automated DB backups: `crontab -l`, `/etc/cron*`, systemd timers, backup logs, and whether a test restore has ever been verified.
  - Check DB/OS patching & uptime: `uptime`, Postgres/Redis versions, and exposed ports (`ss -tulpn` / `docker ps` — e.g. `5432`, `5050` pgAdmin over HTTP, `6379` Redis).
  - Check file permissions on `.env` and `pgbouncer` (`ls -la` — ensure not world-readable/writable).
- **On AWS S3 / Storage (via AWS CLI, strictly read-only, if credentials provided):**
  - Check `get-public-access-block` and `get-bucket-policy` on media/backup buckets (ensure `db_backups/` and private/paid PDFs are not publicly downloadable).
  - Check whether S3 server access logging is enabled and whether paid media URLs return `403` anonymously.

### 3. Authentication, RBAC & Mass-Assignment
- Verify every controller/viewset/router has explicit auth & role/tenant guards (fail-closed by default, no unauthenticated `POST` or missing `@UseGuards` / `permission_classes`).
- Check for dev/test/Play-Store OTP or auth bypasses (`otp == "..."`, `NODE_ENV !== 'production'` super-admin bypasses) and verify they are strictly scoped or removed.
- For Google/Firebase OAuth, verify `aud` (Audience) is validated against the app's Client ID(s) on any `tokeninfo` fallback.
- Check login, OTP, and password-reset endpoints for rate-limiting, attempt lockouts, strong RNG (`crypto.randomInt`), `AUTH_PASSWORD_VALIDATORS`, and whether Redis outages cause fail-open throttling or token revocation.
- Check JWT/refresh token handling (avoid returning refresh tokens in JSON or storing tokens in `localStorage`).
- Check serializers/DTOs (`fields = "__all__"`, `AdminSerializer`, `req.body` spreads) for writable `is_superuser`, `is_staff`, `role`, `admin_roles`, `groups`, or `tenantId`.

### 4. Payments, Billing & Race Conditions
- Verify payment callbacks/webhooks use server-to-server gateway validation or HMAC signatures (never trust redirect params or client `verify` calls alone).
- Verify callbacks check: gateway status in explicit success set (`VALID`/`VALIDATED`), `gateway_tran_id == order_id`, `amount > 0` and exact `amount` + `currency` match, and `val_id` / `transactionId` uniqueness.
- Verify idempotency and concurrency safety (`transaction.atomic()` + `select_for_update()` in Django, `$transaction` + atomic `updateMany` in Prisma) so concurrent IPN + redirect callbacks cannot double-credit.
- Ensure `/fail` and `/cancel` callbacks cannot overwrite `SUCCESS`/`PAID` orders or wipe metadata without verification.
- Check for free-activation fallbacks when gateway env vars are unset.

### 5. Paid Content, IDOR & File Storage
- Check that custom `@action`s or endpoints do not bypass `get_object()` entitlement checks.
- Check secondary endpoints (previews, bookmarks, reports, search, leaderboards, `include: { user: true }`) for leaked `right_answers`, `explanation`, `passwordHash`, or PII.
- Verify paid PDFs/audio/videos live in private storage and are served via short-lived signed URLs after entitlement checks (not public S3/CDN URLs), and that DB stores object keys rather than full bucket URLs.
- Check file upload/presign endpoints for auth, MIME/extension allowlists (watch `.svg` XSS), size limits, and path traversal in key builders.

### 6. Data Model, CI/CD & Test Coverage
- Check for dual sources of truth (e.g., JSON ID lists + link tables), plain-text/integer IDs instead of ForeignKeys, `Float` for monetary values, and `CASCADE` deletes on financial/audit/content records without soft-delete or in-use checks.
- Check `.github/workflows/` for CI test/lint/typecheck gates and safe deploy scripts.
- Check automated test coverage specifically for **auth, RBAC, payment callbacks/replay, and paid-content entitlement**.

---

## Report Output Format

Save the report to `<project-root>/reports/Launch_Readiness_Report_<YYYY-MM-DD>.md` using this structure:

1. **Header & Summary:** Review date, repo/branch, scope, launch-readiness verdict, and count table (`Critical`, `High`, `Medium`, `Low`).
2. **Critical Findings (Blockers):** ID, title, **What it means**, **Fix**, and **Evidence for developers** (`file:line` + observed code).
3. **High Findings (Fix Before Launch):** Same structure or detailed table with `file:line` evidence.
4. **Medium & Low Findings:** Table with Severity, Finding, Plain-Language Impact, and Where (`file:line`).
5. **Done Well:** Security controls already implemented properly (with `file:line`).
6. **Launch Plan:** `Before Launch` / `Within 30 Days` / `Next Quarter`.
7. **How We Checked & Scope Limits:** Table listing each Area (`Servers & Database`, `File Storage (S3)`, `Application Code`, `Data Model`, `Real Data`), Source inspected, and Limits/Unverified items.
8. **Continue Fixing in Antigravity:** Include a ready-to-paste prompt referencing `@reports/Launch_Readiness_Report_<YYYY-MM-DD>.md` so the user can open the repo in a new conversation and fix findings step by step.
