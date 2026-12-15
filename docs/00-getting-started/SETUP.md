# Setup (Windows + WSL2 Ubuntu)

Everything builds and runs **inside WSL2 (Ubuntu)**: the Prosody server, the Python bots and the Lazarus client. The client window appears on the Windows desktop through WSLg. Once setup is done, [STARTUP.md](STARTUP.md) explains how to start and use everything.

> Verified on Windows 11 with Ubuntu 26.04 under WSL2 (2026-12-15): fpc 3.2.2, lazbuild 4.4, Prosody 13.0, OpenSSL 3.5, Python 3.14.

## 0. Windows: WSL2 with Ubuntu

In PowerShell (as administrator), once:

```powershell
wsl --install -d Ubuntu      # restart Windows if asked, then open "Ubuntu" and create your Linux user
wsl --update                 # WSLg, so Linux windows show on the desktop
```

Check inside Ubuntu: `echo $DISPLAY` prints `:0`.

## 1. Get the code

```bash
git clone --recurse-submodules git@github.com:YanekHay/xmpuhi.git
cd xmpuhi
```

`vendor/uxmpp` is a git submodule (our fork of uxmpp with the fixes from [PROGRESS.md §3](../03-progress/PROGRESS.md#3-uxmpp-fixes)). Cloned without it, or cloned before it moved to the fork? Run:

```bash
git submodule sync && git submodule update --init
```

The repo can live in the Linux home (fastest builds) or on a Windows drive (`/mnt/d/...`). Either works, because the setup links it to `~/xmpuhi`: a path without spaces, which the Pascal tools need.

## 2. One command

```bash
bash scripts/setup-wsl.sh
```

It asks for your sudo password once. It is idempotent: run it again any time, for example after a pull that adds an account. It only adds what is missing and never changes existing passwords. What it does:

| Step | Result |
|---|---|
| 1. apt packages | Free Pascal, Lazarus (`lazbuild`), GTK2 headers, Prosody, OpenSSL, Python venv, Gajim |
| 2. Certificates | A local dev CA and a `localhost` certificate in `server/certs/` (git-ignored). The CA is trusted system-wide |
| 3. Prosody | Our host config and certificate installed, server restarted, config checked |
| 4. Accounts | `alice`, `bob`, `thermo`, `poll`, `evil`, `mallory` with random passwords, written to `.env` (git-ignored) |
| 5. Python | venv in `~/.venvs/xmpuhi` with slixmpp and pytest (the repo installed in editable mode) |
| 6. Link | `~/xmpuhi` → the repo |

Then give the accounts their contacts (mutual subscriptions), once:

```bash
source ~/.venvs/xmpuhi/bin/activate
python scripts/seed_roster.py        # prints "alice <-> thermo@localhost: both" etc.
```

| Account | Role |
|---|---|
| `alice` | the person using our client |
| `bob` | a second person: views the UIs alice designs for him (designer demo, D-xx tests) |
| `thermo` | thermostat provider bot |
| `poll` | poll provider bot |
| `evil` | malicious provider, for client tests (C-xx) only |
| `mallory` | a stranger (no subscription), for authorization tests |

## 3. Build and check

```bash
cd ~/xmpuhi
bash scripts/run-tests.sh            # builds everything and runs every suite; ends with ALL PASSED
```

Or just the client:

```bash
cd ~/xmpuhi/client
lazbuild --ws=gtk2 xmpuhi.lpi        # -> client/xmpuhi
./xmpuhi --account=alice             # log line: logged in as alice@localhost/xmpuhi (TLS, certificate verified)
```

Next: [STARTUP.md](STARTUP.md).

## What the script does, by hand

For reference, or when something in the script fails.

**Packages**

```bash
sudo apt update
sudo apt install -y git fpc lazarus libgtk2.0-dev prosody openssl python3-venv python3-pip ca-certificates gajim
```

**Certificates.** Verification stays on; never turn it off to "make it work".

```bash
bash scripts/make-dev-certs.sh localhost server/certs
sudo install -m 644 server/certs/dev-ca.crt /usr/local/share/ca-certificates/xmpuhi-dev-ca.crt
sudo update-ca-certificates
```

**Prosody**

```bash
sudo install -m 644 server/certs/localhost.crt /etc/prosody/certs/localhost.crt
sudo install -m 640 -o root -g prosody server/certs/localhost.key /etc/prosody/certs/localhost.key
sudo install -m 644 server/prosody/xmpuhi.cfg.lua /etc/prosody/conf.d/xmpuhi.cfg.lua
sudo systemctl restart prosody      # WSL without systemd: sudo service prosody restart
sudo prosodyctl check config
```

`prosodyctl about` without sudo prints "unable to find the configuration file". That's harmless: the config is only readable by root.

**Accounts.** One line per account, with the password also put in `.env` as `XMPUHI_<NAME>_PASSWORD=...`:

```bash
sudo prosodyctl register alice localhost "$(grep ^XMPUHI_ALICE_PASSWORD= .env | cut -d= -f2-)"
```

**Python**

```bash
python3 -m venv ~/.venvs/xmpuhi
~/.venvs/xmpuhi/bin/pip install -e ".[dev]"
```

## Other checks

**uxmpp alone (login spike).** Logs in with uxmpp over TLS 1.3 and prints every stanza, with passwords redacted:

```bash
cd ~/xmpuhi/tests/uxmpp
lazbuild --ws=gtk2 login_spike.lpi
./login_spike alice                  # last line: RESULT: PASS (exit code 0)
```

Exit codes and details: [PROGRESS.md §4](../03-progress/PROGRESS.md#4-regression-check-testsuxmpplogin_spike).

**With another XMPP client.** Log in to `alice@localhost` with Gajim (installed by the script) and run `thermo@localhost`'s ad-hoc command. That is the Level-1 fallback (SPEC §3) that any XMPP client can use.
