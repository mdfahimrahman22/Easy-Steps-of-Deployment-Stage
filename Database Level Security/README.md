# Database Level Security: PostgreSQL + Django

নতুন database server ও Django project সুরক্ষিত করার guide। AI agent যাতে পড়ে কাজ করতে পারে, সেভাবে লেখা।

## AI agent-কে যা লিখবেন

```text
Read "Database Level Security/RUNBOOK.md" completely, then secure my database server and Django project.

DB server SSH:        <alias or how to connect>
App server SSH:       <alias or how to connect>
Django project path:  <path>
Server type:          <new and empty | already serving users>
My public IP(s):      <who must reach the database directly>

Start with Phase 0 (read-only) and show me the plan before changing anything.
```

## ফাইলগুলো

| ফাইল | কাজ |
|---|---|
| `RUNBOOK.md` | ধাপে ধাপে পুরো কাজ, যাচাই ও rollback |
| `scripts/generate_certs.sh` | CA ও server certificate বানানো |
| `scripts/renew_server_cert.sh` | একই CA দিয়ে server certificate নবায়ন |
| `scripts/verify_tls.sql` | কোন সংযোগ এনক্রিপ্টেড, তা দেখা |
| `templates/pg_hba.conf.example` | বাইরের সংযোগে TLS বাধ্যতামূলক |
| `templates/pgbouncer.tls.ini` | pooler-এ server যাচাই |
| `templates/docker-compose.pgbouncer.yml` | `ca.crt` mount ও image pin |
| `templates/django_db_options.py` | Django-তে TLS setting |
| `templates/test_django_db_options.py` | তার test |

## চারটি স্তর

1. **Network:** database port-এ কে পৌঁছাতে পারবে (firewall)। সবচেয়ে গুরুত্বপূর্ণ।
2. **Encryption:** পথে data পড়া যাবে না (TLS)।
3. **Verification:** client আসল server-এর সঙ্গেই কথা বলছে (`ca.crt`)।
4. **Access:** প্রতিটি app-এর আলাদা user, শুধু নিজের database (least privilege)।

## সতর্কতা

- এই repository public হতে পারে। **আসল IP, password, key বা certificate এখানে রাখবেন না।**
- `ca.key` ও `server.key` কোনো git repo-তে password ছাড়া রাখবেন না। আলাদা backup রাখুন।
- certificate নিজে থেকে নবায়ন হয় না। বানানোর দিনই মেয়াদের ৬০ ও ৩০ দিন আগের reminder রাখুন।
