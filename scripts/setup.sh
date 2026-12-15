#!/usr/bin/env bash
# One-time development setup. Idempotent: safe to run again at any time.
#
#   bash scripts/setup.sh                  run as your normal user, NOT with sudo
#   bash scripts/setup.sh --skip-packages  install the system packages yourself first
#
# Works on Debian / Ubuntu, natively or under WSL2 on Windows (tested).
# Fedora (dnf) and Arch (pacman) get the same steps with their package names
# (untested). It asks for your sudo password once.
#
# What it does:
#   1. system packages: Free Pascal, Lazarus, GTK2 headers, Prosody, OpenSSL,
#      Python venv (+ Gajim, optional)
#   2. dev CA + localhost certificate (scripts/make-dev-certs.sh), CA trusted system-wide
#   3. Prosody: our host config + certificate, restart, config check
#   4. XMPP accounts with random passwords, written to .env (git-ignored)
#   5. Python venv in ~/.venvs/xmpuhi with slixmpp + pytest (the repo installed editable)
#   6. ~/xmpuhi symlink to the repo
#   7. contacts: alice <-> the bots and bob, mutual subscriptions (scripts/seed_roster.py)
set -euo pipefail
# Debian gives normal users no sbin in PATH; update-ca-certificates and service live there
PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOST=localhost
ACCOUNTS=(alice bob thermo poll evil mallory)
VENV="$HOME/.venvs/xmpuhi"
CLONE_URL="https://github.com/YanekHay/xmpuhi.git"

PKG_APT=(git fpc lazarus libgtk2.0-dev prosody openssl ca-certificates python3-venv python3-pip)
PKG_DNF=(git fpc lazarus gtk2-devel prosody openssl ca-certificates python3 python3-pip)
PKG_PACMAN=(git fpc lazarus gtk2 prosody openssl ca-certificates python python-pip)

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
note() { printf '\033[1;33m!! %s\033[0m\n' "$*"; }
die()  { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }
as_root() { if [[ $EUID -eq 0 ]]; then "$@"; else sudo "$@"; fi; }

SKIP_PACKAGES=0
for arg in "$@"; do
  case "$arg" in
    --skip-packages) SKIP_PACKAGES=1 ;;
    -h|--help) sed -n '2,19p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown option: $arg (see --help)" ;;
  esac
done

# ---------------------------------------------------------------------------
# Checks that fail fast, before anything is installed
# ---------------------------------------------------------------------------
if [[ $EUID -eq 0 && -n "${SUDO_USER:-}" ]]; then
  die "don't run this with sudo: the Python venv and ~/xmpuhi would end up in /root.
Run it as yourself (it asks for the sudo password when it needs it):
  bash scripts/setup.sh"
fi
if [[ $EUID -ne 0 ]] && ! command -v sudo >/dev/null; then
  die "sudo is not installed. Install it (as root), or run this script as root."
fi

IS_WSL=0
grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null && IS_WSL=1

if [[ $IS_WSL -eq 1 && "$REPO" == /mnt/* ]]; then
  note "The repo is on a Windows drive ($REPO).
   That works, but builds are several times slower than in the Linux home folder.
   Recommended: clone it inside Ubuntu instead:
     cd ~ && git clone --recurse-submodules $CLONE_URL"
fi

for p in "$REPO" "$REPO/.env" "$REPO/server/certs"; do
  if [[ -e "$p" && ! -w "$p" ]]; then
    die "$p is not writable by $(id -un) (left over from a run with sudo?). Fix it with:
  sudo chown -R $(id -un): \"$p\""
  fi
done

if [[ ! -f "$REPO/vendor/uxmpp/source/uxmpp.pas" && ! -e "$REPO/.git" ]]; then
  die "vendor/uxmpp is empty, and this is not a git checkout (a ZIP download
does not include the uxmpp submodule). Clone the repo instead:
  git clone --recurse-submodules $CLONE_URL"
fi

if [[ $EUID -ne 0 ]]; then
  step "sudo (asked once)"
  sudo -v
  # keep the sudo timestamp alive while the script runs
  while true; do sudo -n true; sleep 50; kill -0 "$$" 2>/dev/null || exit; done 2>/dev/null &
fi

# ---------------------------------------------------------------------------
step "1/7 system packages"
# ---------------------------------------------------------------------------
LOG="$(mktemp -t xmpuhi-setup.XXXXXX)"
pkg() {  # run the package manager; output goes to $LOG, shown only on failure
  if ! as_root "$@" >>"$LOG" 2>&1; then
    tail -n 25 "$LOG"
    die "package installation failed (full log: $LOG)"
  fi
}
if [[ $SKIP_PACKAGES -eq 1 ]]; then
  echo "skipped (--skip-packages)"
elif command -v apt-get >/dev/null; then
  echo "apt: ${PKG_APT[*]}"
  echo "(several minutes on a fresh system; log: $LOG)"
  as_root apt-get update >>"$LOG" 2>&1 || note "apt-get update reported errors (see $LOG); trying the install anyway"
  pkg env DEBIAN_FRONTEND=noninteractive apt-get install -y "${PKG_APT[@]}"
  # optional: a regular XMPP client, to try the Level-1 fallback by hand
  as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y gajim >>"$LOG" 2>&1 \
    || note "Gajim not installed (optional, only for trying the bots by hand)"
elif command -v dnf >/dev/null; then
  note "Fedora / dnf: these package names are untested"
  echo "dnf: ${PKG_DNF[*]}  (log: $LOG)"
  pkg dnf install -y "${PKG_DNF[@]}"
  as_root dnf install -y gajim >>"$LOG" 2>&1 || note "Gajim not installed (optional)"
elif command -v pacman >/dev/null; then
  note "Arch / pacman: these package names are untested (if it fails, run sudo pacman -Syu first)"
  echo "pacman: ${PKG_PACMAN[*]}  (log: $LOG)"
  pkg pacman -S --needed --noconfirm "${PKG_PACMAN[@]}"
  as_root pacman -S --needed --noconfirm gajim >>"$LOG" 2>&1 || note "Gajim not installed (optional)"
else
  die "no apt-get, dnf or pacman here. Install these yourself (names differ per distro):
  git, Free Pascal (fpc), Lazarus (lazbuild), GTK2 development files, Prosody,
  OpenSSL, CA certificates, Python 3 with venv and pip
then run:  bash scripts/setup.sh --skip-packages"
fi
for tool in git fpc lazbuild prosodyctl openssl python3; do
  command -v "$tool" >/dev/null || die "'$tool' is still missing after installing the packages"
done
python3 -c 'import sys; sys.exit(sys.version_info < (3, 10))' \
  || die "Python 3.10 or newer is needed (found $(python3 --version 2>&1))"

if [[ ! -f "$REPO/vendor/uxmpp/source/uxmpp.pas" ]]; then
  echo "fetching the vendor/uxmpp submodule"
  # safe.directory: on a Windows drive under WSL the files belong to root, and git refuses that
  git -c safe.directory='*' -C "$REPO" submodule sync --quiet
  git -c safe.directory='*' -C "$REPO" submodule update --init
fi

# ---------------------------------------------------------------------------
step "2/7 certificates"
# ---------------------------------------------------------------------------
if [[ ! -f "$REPO/server/certs/$HOST.crt" ]]; then
  bash "$REPO/scripts/make-dev-certs.sh" "$HOST" "$REPO/server/certs"
else
  echo "already present: server/certs/$HOST.crt"
fi
CA="$REPO/server/certs/dev-ca.crt"
if command -v update-ca-certificates >/dev/null && [[ -d /usr/local/share/ca-certificates ]]; then
  as_root install -m 644 "$CA" /usr/local/share/ca-certificates/xmpuhi-dev-ca.crt   # Debian, Ubuntu
  as_root update-ca-certificates >/dev/null 2>&1
elif command -v update-ca-trust >/dev/null; then
  anchors=/etc/pki/ca-trust/source/anchors                                         # Fedora
  [[ -d $anchors ]] || anchors=/etc/ca-certificates/trust-source/anchors             # Arch
  as_root install -D -m 644 "$CA" "$anchors/xmpuhi-dev-ca.crt"
  as_root update-ca-trust
else
  die "don't know how to add a trusted CA on this system: add $CA to the system trust store by hand"
fi
echo "dev CA trusted system-wide (client, Python, openssl, Gajim)"

# ---------------------------------------------------------------------------
step "3/7 Prosody"
# ---------------------------------------------------------------------------
# (tests run as root: these folders may be unreadable for normal users)
for d in /etc/prosody/certs /etc/prosody/conf.d; do
  as_root test -d "$d" || as_root install -d -m 755 "$d"    # keep the distro's modes when they exist
done
for f in crt key; do
  if as_root test -f "/etc/prosody/certs/$HOST.$f" \
     && ! as_root test -f "/etc/prosody/certs/$HOST.$f.distro-orig"; then
    as_root cp -p "/etc/prosody/certs/$HOST.$f" "/etc/prosody/certs/$HOST.$f.distro-orig"
  fi
done
as_root install -m 644 -o root -g root    "$REPO/server/certs/$HOST.crt" "/etc/prosody/certs/$HOST.crt"
as_root install -m 640 -o root -g prosody "$REPO/server/certs/$HOST.key" "/etc/prosody/certs/$HOST.key"
as_root install -m 644 "$REPO/server/prosody/xmpuhi.cfg.lua" /etc/prosody/conf.d/xmpuhi.cfg.lua
# Debian's prosody.cfg.lua includes conf.d/; upstream's default may not
if ! as_root grep -qE '^[[:space:]]*Include[[:space:]]*\(?[[:space:]]*"conf\.d/' /etc/prosody/prosody.cfg.lua; then
  echo 'Include "conf.d/*.cfg.lua"' | as_root tee -a /etc/prosody/prosody.cfg.lua >/dev/null
  echo "added: Include \"conf.d/*.cfg.lua\" to /etc/prosody/prosody.cfg.lua"
fi
if [[ -d /run/systemd/system ]] && command -v systemctl >/dev/null; then
  as_root systemctl enable prosody >/dev/null 2>&1 || true
  as_root systemctl restart prosody
elif command -v service >/dev/null && as_root service prosody restart; then
  :                                    # no systemd (WSL without systemd, Devuan, containers)
else
  as_root prosodyctl restart
fi
as_root prosodyctl check config || note "the config check reported problems (see above)"

# ---------------------------------------------------------------------------
step "4/7 XMPP accounts"
# ---------------------------------------------------------------------------
ENVFILE="$REPO/.env"
touch "$ENVFILE"
chmod 600 "$ENVFILE" 2>/dev/null || true   # refused on a Windows drive; harmless there
for u in "${ACCOUNTS[@]}"; do
  key="XMPUHI_$(echo "$u" | tr a-z A-Z)_PASSWORD"
  # tr -d '\r': tolerate a .env edited on Windows (CRLF)
  pass="$(grep -E "^$key=" "$ENVFILE" | tail -n 1 | cut -d= -f2- | tr -d '\r' || true)"
  if [[ -z "$pass" ]]; then
    pass="$(openssl rand -hex 12)"
    # a .env saved without a final newline must not glue two lines together
    [[ -s "$ENVFILE" && -n "$(tail -c 1 "$ENVFILE")" ]] && echo >> "$ENVFILE"
    echo "$key=$pass" >> "$ENVFILE"
  fi
  # 'register' works on Prosody 0.12/13; fall back to the newer shell command
  if ! as_root prosodyctl register "$u" "$HOST" "$pass" >/dev/null 2>&1; then
    as_root prosodyctl shell user create "$u@$HOST" "$pass" >/dev/null 2>&1 \
      || as_root prosodyctl shell user password "$u@$HOST" "$pass" >/dev/null
  fi
  echo "account $u@$HOST ready ($key in .env)"
done
grep -q '^XMPUHI_HOST=' "$ENVFILE" || echo "XMPUHI_HOST=$HOST" >> "$ENVFILE"

# ---------------------------------------------------------------------------
step "5/7 Python venv ($VENV)"
# ---------------------------------------------------------------------------
# reuse a working venv; make a new one if it is missing or broken (e.g. after a Python upgrade)
if ! "$VENV/bin/python" -c 'import sys' >/dev/null 2>&1; then
  python3 -m venv --clear "$VENV"
fi
"$VENV/bin/python" -m pip install -q --upgrade pip
"$VENV/bin/python" -m pip install -q -e "${REPO}[dev]"
(cd / && "$VENV/bin/python" -c "import slixmpp, pytest, pytest_asyncio, bots.common.config as c
print('slixmpp', slixmpp.__version__, '| pytest', pytest.__version__, '| bots from', c.REPO)")

# ---------------------------------------------------------------------------
step "6/7 ~/xmpuhi -> repo"
# ---------------------------------------------------------------------------
LINK="$HOME/xmpuhi"
if [[ -e "$LINK" && "$(cd "$LINK" && pwd -P)" == "$(cd "$REPO" && pwd -P)" ]]; then
  echo "$LINK is this repo"
elif [[ -L "$LINK" || ! -e "$LINK" ]]; then
  ln -sfn "$REPO" "$LINK"
  echo "$LINK -> $REPO"
else
  note "$LINK exists and is a different folder: left alone.
   Wherever the docs say ~/xmpuhi, use $REPO"
fi

# ---------------------------------------------------------------------------
step "7/7 contacts (scripts/seed_roster.py)"
# ---------------------------------------------------------------------------
# Prosody was just restarted: wait (up to 15 s) until it accepts connections
for _ in $(seq 1 30); do
  (exec 3<>/dev/tcp/127.0.0.1/5222) 2>/dev/null && break
  sleep 0.5
done
"$VENV/bin/python" "$REPO/scripts/seed_roster.py" \
  || die "could not set up the contacts. Is Prosody running? Check with: sudo prosodyctl status
Then run again:  bash scripts/setup.sh"

# ---------------------------------------------------------------------------
step "versions"
# ---------------------------------------------------------------------------
fpc -iV | sed 's/^/fpc /'
lazbuild --version 2>/dev/null | tail -1 | sed 's/^/lazbuild /' || echo "lazbuild missing!"
as_root prosodyctl about 2>/dev/null | grep -m1 -i '^prosody' || true
openssl version
"$VENV/bin/python" --version

if [[ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
  if [[ $IS_WSL -eq 1 ]]; then
    note "No display in this terminal, so the client window cannot open. In PowerShell run
   wsl --update  and  wsl --shutdown, then open Ubuntu again (echo \$DISPLAY should print :0)."
  else
    note "No display in this terminal: run the client and its tests from a desktop session."
  fi
fi

printf '\n\033[1;32mDone.\033[0m Next:\n'
cat <<EOF
  cd ~/xmpuhi && bash scripts/run-tests.sh     # builds everything and runs every suite (about 5 min)
  source ~/.venvs/xmpuhi/bin/activate          # once per terminal, before starting a bot
How to start and use everything: docs/00-getting-started/STARTUP.md
EOF
