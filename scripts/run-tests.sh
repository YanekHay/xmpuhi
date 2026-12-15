#!/usr/bin/env bash
# Build everything and run every test suite (Linux, or Ubuntu under WSL2):
#   bash scripts/run-tests.sh
# Needs: scripts/setup.sh done (Prosody running, .env, venv, contacts), and a
# display for the client tests (a desktop session; WSLg on Windows).
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO" || exit 2
VENV="$HOME/.venvs/xmpuhi"
FAILED=0
step() { printf '\n\033[1m== %s\033[0m\n' "$1"; }
check() { if [ "$1" -eq 0 ]; then echo "-> OK"; else echo "-> FAILED"; FAILED=1; fi; }
die() { printf '\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 2; }

# prerequisites: fail with the fix instead of failing every suite
[ -f "$VENV/bin/activate" ] || die "no Python venv in $VENV: run  bash scripts/setup.sh  first"
source "$VENV/bin/activate"
export PYTHONPATH="$REPO"
python -c 'import slixmpp, pytest, pytest_asyncio' 2>/dev/null \
  || die "the venv lacks slixmpp/pytest/pytest-asyncio: run  bash scripts/setup.sh  again"
[ -f "$REPO/.env" ] || die "no .env (test account passwords): run  bash scripts/setup.sh  first"
command -v lazbuild >/dev/null || die "lazbuild not found: run  bash scripts/setup.sh  first"
(exec 3<>/dev/tcp/127.0.0.1/5222) 2>/dev/null \
  || die "Prosody is not running on port 5222: sudo systemctl start prosody  (no systemd: sudo service prosody start)"
if [ -z "${DISPLAY:-}" ]; then
  printf '\033[1;33m!! no DISPLAY: the client suites (C-xx, D-xx, K-xx) will be SKIPPED, not run\033[0m\n'
fi

# a fresh folder per run: an old log can never make a suite pass, and other
# users' files in /tmp can't get in the way
LOGS="$(mktemp -d -t xmpuhi-tests.XXXXXX)"

step "build: uxmpp login spike, client, client unit tests"
(cd tests/uxmpp && lazbuild -q --ws=gtk2 login_spike.lpi >"$LOGS/build-login_spike.log" 2>&1); check $?
(cd client && lazbuild -q --ws=gtk2 xmpuhi.lpi >"$LOGS/build-client.log" 2>&1); check $?
(cd client/tests && mkdir -p lib && fpc -O1 -Fu../rui -FUlib -FElib ruitests.lpr >"$LOGS/build-ruitests.log" 2>&1); check $?

step "uxmpp: login over TLS 1.3 (alice, thermo)"
(cd tests/uxmpp && for a in alice thermo; do ./login_spike $a 15 | grep -m1 'RESULT: PASS' || exit 1; done); check $?

step "uxmpp: TLS certificate verification (6 cases)"
(cd tests/uxmpp && bash tls_verify_test.sh | tee "$LOGS/tls_verify.log" | tail -1 | grep -q '0 failed'); check $?

step "client/rui unit tests (parser limits, revision rules, dirty fields, images)"
client/tests/lib/ruitests -a --format=plain > "$LOGS/ruitests.log" 2>&1
grep -E 'Number of (run tests|errors|failures)' "$LOGS/ruitests.log"
grep -q 'Number of failures:  0' "$LOGS/ruitests.log" && grep -q 'Number of errors:    0' "$LOGS/ruitests.log"; check $?

step "provider conformance P-01..P-19 (thermostat, poll)"
python -m pytest tests/provider -q -p no:cacheprovider 2>&1 | tee "$LOGS/provider.log" | tail -2; check ${PIPESTATUS[0]}

step "client conformance C-01..C-20 (against bots.evil) + designer and live view D-01..D-12 + contacts K-01..K-06"
python -m pytest tests/client -q -p no:cacheprovider 2>&1 | tee "$LOGS/client.log" | tail -2; check ${PIPESTATUS[0]}

echo
if [ $FAILED -eq 0 ]; then echo "ALL PASSED"; else echo "SOME SUITES FAILED (logs: $LOGS)"; fi
exit $FAILED
