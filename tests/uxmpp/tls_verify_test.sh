#!/usr/bin/env bash
# U3 regression test: uxmpp must verify the server certificate and its name,
# and must drop the connection (not hang) when verification fails.
#
# Needs: the local Prosody from scripts/setup-wsl.sh, a built login_spike,
# python3, openssl. Run from anywhere:  bash tests/uxmpp/tls_verify_test.sh
set -u
cd "$(dirname "$0")"
REPO=$(cd ../.. && pwd)
SPIKE=./login_spike
FAKE_PORT=5399
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

[ -x "$SPIKE" ] || { echo "build first: lazbuild --ws=gtk2 login_spike.lpi"; exit 2; }
DEV_CA="$REPO/server/certs/dev-ca.crt"
[ -f "$DEV_CA" ] || { echo "missing $DEV_CA - run scripts/setup-wsl.sh"; exit 2; }

pass=0; fail=0
check() {   # name expected-exit expected-text  (output in $TMP/out)
  local name=$1 want_exit=$2 want_text=$3 got_exit=$4
  if [ "$got_exit" = "$want_exit" ] && grep -q -- "$want_text" "$TMP/out"; then
    echo "PASS  $name"; pass=$((pass+1))
  else
    echo "FAIL  $name (exit $got_exit, wanted $want_exit + '$want_text')"
    sed 's/^/      /' "$TMP/out" | tail -8; fail=$((fail+1))
  fi
}

fake() {    # start the fake server with cert $1 key $2
  python3 fake_starttls_server.py "$FAKE_PORT" "$1" "$2" > "$TMP/fake" 2>&1 &
  FAKE_PID=$!
  for _ in $(seq 50); do grep -q listening "$TMP/fake" 2>/dev/null && return; sleep 0.1; done
}

# 1. real Prosody, cert from the dev CA (in the system store), name localhost
timeout 30 "$SPIKE" alice 15 > "$TMP/out" 2>&1; rc=$?
check "valid certificate, right name -> login" 0 "RESULT: PASS" $rc

# 2. trusted certificate, but for another name (localhost != wrong.test)
fake "$REPO/server/certs/localhost.crt" "$REPO/server/certs/localhost.key"
XMPUHI_PASSWORD=dummy-never-sent XMPUHI_CONNECT_HOST=127.0.0.1 XMPUHI_CONNECT_PORT=$FAKE_PORT \
  timeout 30 "$SPIKE" alice@wrong.test 15 > "$TMP/out" 2>&1; rc=$?
wait $FAKE_PID 2>/dev/null; cat "$TMP/fake" >> "$TMP/out"
check "trusted cert, wrong name -> refused + disconnected" 1 "hostname mismatch" $rc
grep -q "refused by client" "$TMP/out" || { echo "FAIL  (fake server says the handshake was accepted)"; fail=$((fail+1)); }
if grep -q "client sent SNI 'wrong.test'" "$TMP/out"; then
  echo "PASS  SNI carries the JID domain"; pass=$((pass+1))
else
  echo "FAIL  SNI not sent / wrong name"; fail=$((fail+1))
fi

# 3. self-signed certificate (not from any trusted CA), right name
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=localhost" \
  -addext "subjectAltName=DNS:localhost" -keyout "$TMP/ss.key" -out "$TMP/ss.crt" 2>/dev/null
fake "$TMP/ss.crt" "$TMP/ss.key"
XMPUHI_PASSWORD=dummy-never-sent XMPUHI_CONNECT_HOST=127.0.0.1 XMPUHI_CONNECT_PORT=$FAKE_PORT \
  timeout 30 "$SPIKE" alice@localhost 15 > "$TMP/out" 2>&1; rc=$?
wait $FAKE_PID 2>/dev/null; cat "$TMP/fake" >> "$TMP/out"
check "untrusted (self-signed) cert -> refused + disconnected" 1 "self-signed certificate" $rc

# 4. system CA store hidden -> the dev CA is not trusted any more
SSL_CERT_FILE=/nonexistent SSL_CERT_DIR=/nonexistent \
  timeout 30 "$SPIKE" alice 15 > "$TMP/out" 2>&1; rc=$?
# (Prosody sends the CA along, so OpenSSL says "self-signed certificate in
# certificate chain"; without it, "unable to get local issuer certificate")
check "CA not trusted -> refused + disconnected" 1 "TLS certificate verification failed" $rc

# 5. same, but the dev CA given explicitly (CertCAFile)
SSL_CERT_FILE=/nonexistent SSL_CERT_DIR=/nonexistent XMPUHI_CA_FILE="$DEV_CA" \
  timeout 30 "$SPIKE" alice 15 > "$TMP/out" 2>&1; rc=$?
check "CA given via CertCAFile -> login" 0 "RESULT: PASS" $rc

echo "---- $pass passed, $fail failed"
[ "$fail" = 0 ]
