#!/usr/bin/env bash
# Build everything and run every test suite. Run inside WSL from the repo root:
#   bash scripts/run-tests.sh
# Needs: setup-wsl.sh done (Prosody running, .env, venv), scripts/seed_roster.py
# run once, and a display for the client tests (WSLg).
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO"
source "$HOME/.venvs/xmpuhi/bin/activate"
export PYTHONPATH="$REPO"
FAILED=0
step() { printf '\n\033[1m== %s\033[0m\n' "$1"; }
check() { if [ "$1" -eq 0 ]; then echo "-> OK"; else echo "-> FAILED"; FAILED=1; fi; }

step "build: uxmpp login spike, client, client unit tests"
(cd tests/uxmpp && lazbuild -q --ws=gtk2 login_spike.lpi >/tmp/xb1.log 2>&1); check $?
(cd client && lazbuild -q --ws=gtk2 xmpuhi.lpi >/tmp/xb2.log 2>&1); check $?
(cd client/tests && mkdir -p lib && fpc -O1 -Fu../rui -FUlib -FElib ruitests.lpr >/tmp/xb3.log 2>&1); check $?

step "uxmpp: login over TLS 1.3 (alice, thermo)"
(cd tests/uxmpp && for a in alice thermo; do ./login_spike $a 15 | grep -m1 'RESULT: PASS' || exit 1; done); check $?

step "uxmpp: TLS certificate verification (6 cases)"
(cd tests/uxmpp && bash tls_verify_test.sh | tail -1 | grep -q '0 failed'); check $?

step "client/rui unit tests (parser limits, revision rules, dirty fields, images)"
client/tests/lib/ruitests -a --format=plain > /tmp/ruitests.log 2>&1
grep -E 'Number of (run tests|errors|failures)' /tmp/ruitests.log
grep -q 'Number of failures:  0' /tmp/ruitests.log && grep -q 'Number of errors:    0' /tmp/ruitests.log; check $?

step "provider conformance P-01..P-19 (thermostat, poll)"
python -m pytest tests/provider -q -p no:cacheprovider 2>&1 | tail -2; check ${PIPESTATUS[0]}

step "client conformance C-01..C-20 (against bots.evil) + designer and live view D-01..D-12 + contacts K-01..K-06"
python -m pytest tests/client -q -p no:cacheprovider 2>&1 | tail -2; check ${PIPESTATUS[0]}

echo
if [ $FAILED -eq 0 ]; then echo "ALL PASSED"; else echo "SOME SUITES FAILED"; fi
exit $FAILED
