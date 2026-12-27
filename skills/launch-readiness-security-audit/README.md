# `launch-readiness-security-audit` Skill — Installation & Usage Guide

This skill teaches **Antigravity** and **Claude Code** how to perform a read-only, 6-layer cybersecurity and launch-readiness audit on **Django** and **Node.js** (NestJS, Express, Next.js, Prisma) repositories and save a dated, evidence-backed report to `reports/Launch_Readiness_Report_<YYYY-MM-DD>.md`.

---

## 1. Install on Any PC

Copy the `launch-readiness-security-audit` folder into your global skills directory:

### Antigravity

- **Windows (PowerShell):**
  ```powershell
  Copy-Item -Recurse -Force "W:\Github\Easy-Steps-of-Deployment-Stage\skills\launch-readiness-security-audit" "$env:USERPROFILE\.gemini\config\skills\launch-readiness-security-audit"
  ```
- **macOS / Linux:**
  ```bash
  mkdir -p ~/.gemini/config/skills
  cp -r /path/to/Easy-Steps-of-Deployment-Stage/skills/launch-readiness-security-audit ~/.gemini/config/skills/
  ```

### Claude Code

- **Windows (PowerShell):**
  ```powershell
  Copy-Item -Recurse -Force "W:\Github\Easy-Steps-of-Deployment-Stage\skills\launch-readiness-security-audit" "$env:USERPROFILE\.claude\skills\launch-readiness-security-audit"
  ```
- **macOS / Linux:**
  ```bash
  mkdir -p ~/.claude/skills
  cp -r /path/to/Easy-Steps-of-Deployment-Stage/skills/launch-readiness-security-audit ~/.claude/skills/
  ```

*(Restart or open a new conversation after copying so the agent discovers the skill.)*

---

## 2. How to Use

Open any Django or Node.js repository in Antigravity or Claude Code and ask:

> Run a launch-readiness security audit on this project and save the report to `reports/`.

### What the Audit Covers

1. **Git, Secrets & Supply Chain** — `.gitignore`, tracked `.env*`/keys, hardcoded fallback secrets, unmerged security branches, EOL dependencies, untrusted CDN scripts.
2. **Infrastructure, Docker, Live Servers & S3 (Read-Only)** — `.dockerignore` vs `COPY`, non-root container user, `DEBUG`, `CORS`, `ALLOWED_HOSTS`, `helmet`/HSTS, cookies; plus (when you provide AWS/SSH credentials) **read-only** live checks for `crontab -l` DB backups, OS/Postgres patching, exposed ports, and S3 bucket public access.
3. **Authentication, RBAC & Mass-Assignment** — missing route guards, OTP/OAuth bypasses, `aud` validation, rate limiting, `localStorage` tokens, writable `is_superuser`/`role`/`groups` fields.
4. **Payments, Billing & Race Conditions** — server-to-server gateway verification, `tran_id`/`val_id`/amount/currency checks, `select_for_update()` / `$transaction` idempotency, unauthenticated `/fail` or `/cancel` tampering.
5. **Paid Content, IDOR & File Storage** — bypassed `get_object()`, answer/PII leaks, public S3/CDN URLs vs signed URLs, full URLs vs object keys, upload validation & path traversal.
6. **Data Model, CI/CD & Test Coverage** — dual sources of truth, plain-text IDs vs FKs, `CASCADE` deletes without soft-delete/in-use checks, CI gates, and auth/RBAC/payment test coverage.
7. **How We Checked & Scope Limits** — explicit table documenting what was inspected vs. what remains unverified.

### Files in This Folder

- `SKILL.md` — The agent instruction file read automatically by Antigravity / Claude Code.
- `README.md` — This installation and usage guide.
