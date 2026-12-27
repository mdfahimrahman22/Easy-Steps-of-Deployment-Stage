#!/usr/bin/env bash
# Sign a new server certificate with the existing CA and server key.
# Usage: bash renew_server_cert.sh <certificate dir>
set -euo pipefail

cd "${1:?certificate directory is required}"

openssl x509 -req -sha256 -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
    -days 825 -extfile san.ext -out server.crt.new

openssl verify -CAfile ca.crt server.crt.new
if [ "$(openssl x509 -in server.crt.new -noout -pubkey)" != "$(openssl pkey -in server.key -pubout)" ]; then
    echo "server.crt.new does not match server.key" >&2
    exit 1
fi

cp server.crt "server.crt.old-$(date +%Y%m%d)"
mv server.crt.new server.crt
openssl x509 -in server.crt -noout -enddate
echo "Now install server.crt on the DB server and run SELECT pg_reload_conf();"
