#!/usr/bin/env bash
# Create a local development CA and a TLS certificate for the XMPP host,
# signed by that CA. Our client is configured to trust dev-ca.crt, so
# certificate verification (PLAN U3) stays ON during development.
#
# Usage: scripts/make-dev-certs.sh [host] [out-dir]
#   host     default: localhost
#   out-dir  default: server/certs   (git-ignored)
set -euo pipefail

HOST="${1:-localhost}"
OUT="${2:-server/certs}"
DAYS=825

mkdir -p "$OUT"
cd "$OUT"

if [[ ! -f dev-ca.key ]]; then
  openssl req -x509 -newkey rsa:3072 -nodes -sha256 -days "$DAYS" \
    -keyout dev-ca.key -out dev-ca.crt \
    -subj "/CN=xmpuhi dev CA" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign"
  echo "created CA: $OUT/dev-ca.crt"
fi

openssl req -newkey rsa:3072 -nodes -sha256 \
  -keyout "$HOST.key" -out "$HOST.csr" -subj "/CN=$HOST"

cat > "$HOST.ext" <<EOF
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:$HOST
EOF

openssl x509 -req -in "$HOST.csr" -CA dev-ca.crt -CAkey dev-ca.key \
  -CAcreateserial -days "$DAYS" -sha256 -extfile "$HOST.ext" -out "$HOST.crt"

rm -f "$HOST.csr" "$HOST.ext"
openssl verify -CAfile dev-ca.crt "$HOST.crt"
echo "created server cert: $OUT/$HOST.crt (+ $HOST.key)"
