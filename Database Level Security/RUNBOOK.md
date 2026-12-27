# Runbook: secure a PostgreSQL server and a Django project

Audience: an AI agent (or engineer) working for the server owner.
Assumes PostgreSQL 16 in Docker, Django, and optionally PgBouncer. Adapt paths to what you find.

## 0. Rules for the agent

1. Phase 0 is read-only. Present a plan with the impact and rollback of each step, and wait for approval.
2. Ask before every change to a server that already serves users. State what can fail.
3. Never delete data, drop anything, remove a volume or run `docker compose down -v`.
4. Never run Django migrations unless the owner asks.
5. Never print, commit or send private keys or passwords. Only `ca.crt` may be handed to others.
6. Back up every file before editing it. Confirm that a current database backup exists.
7. Do not change anything during the backup window.
8. Verify after each phase. Stop and roll back if a check fails.

## Phase 0: Discover (read-only)

Record the answers before planning.

| Question | How to check |
|---|---|
| PostgreSQL version and container name | `docker ps` |
| Data directory on the host and its owner uid | `docker inspect <pg> --format '{{json .Mounts}}'`, `ls -ln` |
| Published ports and bind address | `docker ps` (`0.0.0.0:5432` means public) |
| Cloud firewall rules for 5432 and admin UIs | cloud console or CLI |
| TLS state | `SHOW ssl;` |
| Access rules | `SELECT * FROM pg_hba_file_rules;` |
| Every database, role and superuser | `\l`, `\du` |
| Every client and where it connects from | `scripts/verify_tls.sql` |
| Other projects sharing this server | ask the owner |
| Poolers and their config files | `docker ps`, `pgbouncer.ini` |
| Backup jobs and their schedule | `crontab -l`, `systemctl list-timers` |

Run SQL with `docker exec -it <pg> psql -U postgres`.

For a server already in use, record connections for at least three days, then turn logging off:

```sql
ALTER SYSTEM SET log_connections = 'on';
SELECT pg_reload_conf();
-- after the observation period
ALTER SYSTEM RESET log_connections;
SELECT pg_reload_conf();
```

## Phase 1: Network

- Allow 5432 (or the pooler port) only from the app servers' private addresses and the owner's approved IPs.
- Docker published ports bypass `ufw`. Use the cloud firewall (security group or NSG), or bind the port to a private address: `"10.0.0.5:5432:5432"`.
- Add the narrow rules first, then remove the broad ones.
- Admin UIs (pgAdmin, CloudBeaver): no public access, or an SSH tunnel: `ssh -L 5050:127.0.0.1:5050 <server>`.

Rollback: re-create the removed rule (export the rules first).

## Phase 2: Access

One login role per application, never the superuser:

```sql
CREATE ROLE myapp_user LOGIN;
\password myapp_user
CREATE DATABASE myapp_db OWNER myapp_user;
REVOKE CONNECT ON DATABASE myapp_db FROM PUBLIC;
```

- Use `scram-sha-256` (`SHOW password_encryption;`).
- The owner types passwords; do not put them in commands, logs or files in git.
- On a server in use, changing an app's role or password needs its own plan.

## Phase 3: Certificates

Run on the owner's machine, not on the server, in a folder that git ignores:

```bash
bash scripts/generate_certs.sh ./tls "IP:<public-ip>,IP:<private-ip>,IP:127.0.0.1,DNS:<db-hostname>"
```

Every address a `verify-full` client uses must be in that list.

Rehearse: PostgreSQL must **start** with the files, a reload does not prove it.

```bash
docker run -d --name ssltest --network none -e POSTGRES_PASSWORD=throwaway \
  -v <dir with server.crt and server.key, key owned by 999 mode 600>:/certs:ro postgres:16 \
  -c ssl=on -c ssl_cert_file=/certs/server.crt -c ssl_key_file=/certs/server.key
docker exec ssltest psql "host=127.0.0.1 user=postgres sslmode=require" -c "SELECT ssl, version FROM pg_stat_ssl WHERE pid = pg_backend_pid();"
docker rm -f -v ssltest   # this throwaway container only
```

Ask the owner to store a protected second copy of `ca.key`, and to set reminders 60 and 30 days before the server certificate expires.

## Phase 4: Enable TLS (reload, no restart)

```bash
# PGDATA is the host path of the data directory; 999 is the postgres uid in the official image.
cp $PGDATA/pg_hba.conf $PGDATA/postgresql.auto.conf <backup dir>
install -o 999 -g 999 -m 644 server.crt $PGDATA/server.crt
install -o 999 -g 999 -m 600 server.key $PGDATA/server.key
shred -u server.key   # the temporary copy uploaded to the server
```

```sql
ALTER SYSTEM SET ssl = 'on';
ALTER SYSTEM SET ssl_min_protocol_version = 'TLSv1.2';
SELECT pg_reload_conf();
SHOW ssl;
```

Check the log for `SSL configuration was not reloaded`. If it appears, do not restart; fix the files first.

Rollback: `ALTER SYSTEM SET ssl = 'off'; SELECT pg_reload_conf();`

## Phase 5: Clients verify the server

### 5.1 PgBouncer (development first, then production)

1. Copy `ca.crt` next to `pgbouncer.ini` **before** deploying the mount. A missing file makes Docker create a directory with that name.
2. Apply `templates/docker-compose.pgbouncer.yml`, pinned to the image already running.
3. Add the lines in `templates/pgbouncer.tls.ini` to the live config. Check that the file ends with a newline first.
4. Recreate the pooler in a quiet period. **In-flight requests fail** while it restarts (expect seconds, possibly more than ten). Avoid payments, exams and other critical flows.

With PgBouncer, the app-to-pooler hop stays unencrypted. That is acceptable only inside one host's private Docker network.

### 5.2 Django connecting directly

1. Copy `templates/django_db_options.py` into the project and use it in `settings.py`:

```python
DATABASES["default"]["OPTIONS"] = build_database_options(
    USE_PGBOUNCER,
    sslmode=os.environ.get("DB_SSLMODE", ""),
    sslrootcert=os.environ.get("DB_SSLROOTCERT", ""),
)
```

2. Add the test from `templates/test_django_db_options.py` and run it.
3. Set `DB_SSLMODE=verify-ca` (or `verify-full`) and `DB_SSLROOTCERT=<path to ca.crt>` in the environment.
4. Add both names to `.env.example`, and `*.key *.crt *.csr *.srl *.pem` to `.gitignore`.

Do not put TLS options on the app side when it connects to a local PgBouncer that has no TLS.

### 5.3 Other clients

| Client | Default | To verify the server |
|---|---|---|
| `psql`, libpq, psycopg | `prefer` | `PGSSLMODE=verify-ca`, `PGSSLROOTCERT` |
| Prisma 6 (Node.js, NestJS) | `prefer` | `?sslmode=require&sslcert=<ca.crt>&sslaccept=strict` (test it) |
| node-postgres (`pg`) | **no TLS** | `ssl: { ca, rejectUnauthorized: true }` |

`prefer` and `require` encrypt but do not verify the server.

## Phase 6: Require TLS

First run `scripts/verify_tls.sql`: every client outside the private subnet must show `ssl = t`.

Then replace only the final catch-all line of `pg_hba.conf` with the lines in `templates/pg_hba.conf.example`. Keep the `local` and loopback lines (backup jobs use them).

```sql
SELECT line_number, error FROM pg_hba_file_rules WHERE error IS NOT NULL;
SELECT pg_reload_conf();
```

Reload only if the query returns no rows. Once every private client shows `ssl = t`, the private line can become `hostssl` too.

A new, empty server can use `hostssl` from the start.

Rollback: restore the saved `pg_hba.conf`, then `SELECT pg_reload_conf();`.

## Phase 7: Django and server hygiene

- `DEBUG=False`; secrets only from the environment; `.env*` in `.gitignore`.
- The app's database role is not a superuser.
- SSH with keys only; database and admin ports closed to the public.
- Automated backups stored off the server, and one restore test.
- DRF: explicit `permission_classes` on every view.

## Done when

- [ ] 5432 (and admin ports) are reachable only from approved addresses.
- [ ] `SHOW ssl` is `on`; no SSL errors in the log.
- [ ] Every session shows `ssl = t`.
- [ ] From outside, `psql "... sslmode=disable"` is rejected.
- [ ] From outside, `psql "... sslmode=verify-ca sslrootcert=ca.crt"` works.
- [ ] Login, a write operation, background jobs and backups work.
- [ ] `ca.key` has a second protected copy and no key is in git.
- [ ] Expiry reminders are set.

## Renewing the server certificate

```bash
bash scripts/renew_server_cert.sh ./tls
```

Then install `server.crt` as in Phase 4 and run `SELECT pg_reload_conf();`. The CA is unchanged, so clients need nothing.
**Never run `generate_certs.sh` again for a renewal**: a new CA breaks every client holding the old `ca.crt`.

## Lessons from a real rollout

- Observe before enforcing, and enforce last.
- A reload is safe; recreating a pooler is not. One recreation at a busy hour caused 88 failed requests in 11 seconds.
- Pin container images, so a deploy does not upgrade PgBouncer by surprise.
- Check the current time and traffic before a restart, not only the planned time.
