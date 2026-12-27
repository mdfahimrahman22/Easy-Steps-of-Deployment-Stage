#!/usr/bin/env bash
# Create a private CA and a PostgreSQL server certificate. Run once per server.
# Usage: bash generate_certs.sh <output dir> "IP:1.2.3.4,IP:10.0.0.5,IP:127.0.0.1,DNS:db.internal"
set -euo pipefail

OUT="${1:?output directory is required}"
SAN="${2:?subjectAltName list is required}"

mkdir -p "$OUT"
cd "$OUT"

# Refuse to replace an existing CA: every client holding the old ca.crt would stop trusting the server.
if [ -e ca.key ] || [ -e ca.crt ]; then
    echo "A CA already exists in $OUT. Use renew_server_cert.sh instead." >&2
    exit 1
fi

# Git Bash would otherwise rewrite "/CN=..." into a Windows path.
export MSYS_NO_PATHCONV=1
umask 077

printf 'subjectAltName=%s\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' "$SAN" > san.ext

openssl req -x509 -new -nodes -newkey rsa:4096 -sha256 -days 3650 \
    -subj "/CN=Private DB CA" -keyout ca.key -out ca.crt
openssl req -new -nodes -newkey rsa:2048 -subj "/CN=postgres-server" -keyout server.key -out server.csr
openssl x509 -req -sha256 -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
    -days 825 -extfile san.ext -out server.crt

openssl verify -CAfile ca.crt server.crt
openssl x509 -in server.crt -noout -enddate
printf '*\n' > .gitignore
echo "Done. Back up ca.key somewhere safe and set expiry reminders."
