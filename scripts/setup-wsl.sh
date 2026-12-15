#!/usr/bin/env bash
# One-time (idempotent) development setup for Ubuntu under WSL2.
# Run it as your normal user, from anywhere:   bash scripts/setup-wsl.sh
# It asks for your sudo password once.
#
# What it does:
#   1. apt packages: Free Pascal, Lazarus, Prosody, Python venv, Gajim, OpenSSL
#   2. dev CA + localhost certificate (scripts/make-dev-certs.sh), CA trusted system-wide
#   3. Prosody: our host config + certificate, restart, config check
#   4. XMPP accounts with random passwords, written to .env (git-ignored)
#   5. Python venv in ~/.venvs/xmpuhi with slixmpp + pytest
#   6. ~/xmpuhi symlink to the repo (a path without spaces, for the Pascal tools)
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOST=localhost
ACCOUNTS=(alice bob thermo poll evil mallory)
VENV="$HOME/.venvs/xmpuhi"

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

step "sudo (asked once)"
sudo -v
# keep the sudo timestamp alive while the script runs
while true; do sudo -n true; sleep 50; kill -0 "$$" 2>/dev/null || exit; done 2>/dev/null &

step "1/6 apt packages"
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
  fpc lazarus libgtk2.0-dev prosody python3-venv python3-pip openssl git ca-certificates gajim

step "2/6 certificates"
if [[ ! -f "$REPO/server/certs/$HOST.crt" ]]; then
  bash "$REPO/scripts/make-dev-certs.sh" "$HOST" "$REPO/server/certs"
else
  echo "already present: server/certs/$HOST.crt"
fi
sudo install -m 644 "$REPO/server/certs/dev-ca.crt" /usr/local/share/ca-certificates/xmpuhi-dev-ca.crt
sudo update-ca-certificates >/dev/null
echo "dev CA trusted system-wide (Gajim, Python, openssl)"

step "3/6 Prosody"
sudo install -d -m 755 /etc/prosody/certs
for f in crt key; do
  if [[ -f "/etc/prosody/certs/$HOST.$f" && ! -f "/etc/prosody/certs/$HOST.$f.distro-orig" ]]; then
    sudo cp -p "/etc/prosody/certs/$HOST.$f" "/etc/prosody/certs/$HOST.$f.distro-orig"
  fi
done
sudo install -m 644 -o root -g root    "$REPO/server/certs/$HOST.crt" "/etc/prosody/certs/$HOST.crt"
sudo install -m 640 -o root -g prosody "$REPO/server/certs/$HOST.key" "/etc/prosody/certs/$HOST.key"
sudo install -m 644 "$REPO/server/prosody/xmpuhi.cfg.lua" /etc/prosody/conf.d/xmpuhi.cfg.lua
sudo systemctl enable prosody >/dev/null 2>&1 || true
sudo systemctl restart prosody
sudo prosodyctl check config || echo "!! config check reported problems (see above)"

step "4/6 XMPP accounts"
ENVFILE="$REPO/.env"
touch "$ENVFILE"
for u in "${ACCOUNTS[@]}"; do
  key="XMPUHI_$(echo "$u" | tr a-z A-Z)_PASSWORD"
  pass="$(grep -E "^$key=" "$ENVFILE" | cut -d= -f2- || true)"
  if [[ -z "$pass" ]]; then
    pass="$(openssl rand -hex 12)"
    echo "$key=$pass" >> "$ENVFILE"
  fi
  # 'register' works on Prosody 0.12/13; fall back to the newer shell command
  if ! sudo prosodyctl register "$u" "$HOST" "$pass" >/dev/null 2>&1; then
    sudo prosodyctl shell user create "$u@$HOST" "$pass" >/dev/null 2>&1 \
      || sudo prosodyctl shell user password "$u@$HOST" "$pass" >/dev/null
  fi
  echo "account $u@$HOST ready ($key in .env)"
done
grep -q '^XMPUHI_HOST=' "$ENVFILE" || echo "XMPUHI_HOST=$HOST" >> "$ENVFILE"

step "5/6 Python venv ($VENV)"
python3 -m venv "$VENV"
"$VENV/bin/pip" install -q --upgrade pip
"$VENV/bin/pip" install -q -e "$REPO[dev]"
"$VENV/bin/python" -c "import slixmpp; print('slixmpp', slixmpp.__version__)"

step "6/6 ~/xmpuhi -> repo"
if [[ "$REPO" != "$HOME/xmpuhi" ]]; then
  ln -sfn "$REPO" "$HOME/xmpuhi"
  echo "$HOME/xmpuhi -> $REPO"
fi

step "versions"
fpc -iV | sed 's/^/fpc /'
lazbuild --version 2>/dev/null | tail -1 | sed 's/^/lazbuild /' || echo "lazbuild missing!"
prosodyctl about 2>/dev/null | grep -m1 -i '^prosody' || true
openssl version

printf '\n\033[1;32mDone.\033[0m Activate Python with:  source %s/bin/activate\n' "$VENV"
