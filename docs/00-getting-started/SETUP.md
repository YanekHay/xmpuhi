# Setup

Everything runs on Linux: the Prosody server, the Python bots and the Lazarus client. On Windows it runs inside WSL2 (Ubuntu), and the client window appears on the Windows desktop through WSLg. Once setup is done, [STARTUP.md](STARTUP.md) explains how to start and use everything.

| Your system | What to do |
|---|---|
| **Debian, Ubuntu** (and derivatives: Mint, Pop!_OS, ...) | Sections 1 to 3. One script does everything |
| **Windows 10 / 11** | [Section 0](#0-windows-only-wsl2-with-ubuntu) first, then sections 1 to 3 in the Ubuntu terminal |
| Fedora, Arch | Sections 1 to 3. The script uses `dnf` / `pacman`, but those package names are untested |
| Other Linux | Install the [packages](#packages) yourself, then `bash scripts/setup.sh --skip-packages` |
| macOS | Not supported: use a Linux virtual machine |

> Tested on 2026-12-15 with Ubuntu 26.04 under WSL2 on Windows 11: fpc 3.2.2, lazbuild 4.4, Prosody 13.0, OpenSSL 3.5, Python 3.14. Older Debian/Ubuntu releases get the same packages in older versions (Lazarus, Prosody); they were not tested.

You need an internet connection (packages, Python libraries, the uxmpp submodule), a user that can use `sudo`, and some patience on the first run: the package downloads take several minutes.

## 0. Windows only: WSL2 with Ubuntu

In **PowerShell** (as administrator), once:

```powershell
wsl --install -d Ubuntu     # restart Windows if asked; Ubuntu then asks for a new Linux user name and password
wsl --set-default Ubuntu    # needed if Docker Desktop is installed, otherwise "wsl" and "bash" open its docker-desktop
wsl --update                # WSLg, so Linux windows appear on the Windows desktop
```

Then open the **Ubuntu** terminal: Start menu → *Ubuntu*, or `wsl -d Ubuntu` in PowerShell. **Every command from here on runs in that Ubuntu terminal, not in PowerShell.** The prompt looks like `you@PC:~$`. Windows PowerShell rejects `&&`, and its `bash` may start a different Linux.

Check that Linux windows can open: `echo $DISPLAY` prints `:0`.

## 1. Get the code

In a Linux terminal (on Windows: the Ubuntu terminal):

```bash
sudo apt update && sudo apt install -y git     # only if git is missing (Fedora: sudo dnf install git, Arch: sudo pacman -S git)
cd ~
git clone --recurse-submodules https://github.com/YanekHay/xmpuhi.git
cd xmpuhi
```

- **HTTPS needs no GitHub account or key.** The SSH address (`git@github.com:...`) works only with an SSH key added to your GitHub account; without one it fails with `Permission denied (publickey)`.
- `vendor/uxmpp` is a git submodule (our fork of uxmpp with the fixes from [PROGRESS.md §3](../03-progress/PROGRESS.md#3-uxmpp-fixes)). If it is missing, the setup script fetches it. A **ZIP download** from GitHub does not contain it, so clone with git.
- On Windows, clone inside Ubuntu as above (into `~`, the Linux home), not onto a Windows drive (`/mnt/c/...`). A Windows drive works too, but builds there are much slower.

## 2. One command

```bash
bash scripts/setup.sh
```

Run it as your normal user, **not with `sudo`**. It asks for your sudo password itself, once. It is idempotent: run it again any time, for example after a pull that adds an account. It only adds what is missing and never changes existing passwords.

| Step | Result |
|---|---|
| 1. Packages | Free Pascal, Lazarus (`lazbuild`), GTK2 headers, Prosody, OpenSSL, Python venv. Gajim too, if available (optional). The package output goes to a log file; only errors are shown |
| 2. Certificates | A local dev CA and a `localhost` certificate in `server/certs/` (git-ignored). The CA is trusted system-wide |
| 3. Prosody | Our host config and certificate installed, server restarted (systemd or not), config checked |
| 4. Accounts | `alice`, `bob`, `thermo`, `poll`, `evil`, `mallory` with random passwords, written to `.env` (git-ignored) |
| 5. Python | venv in `~/.venvs/xmpuhi` with slixmpp, pytest and the repo (editable install) |
| 6. Link | `~/xmpuhi` → the repo. The commands in these docs use that path |
| 7. Contacts | alice ↔ the bots and bob, two-way subscriptions (`scripts/seed_roster.py`) |

It ends with `Done.` and the versions it found. Two messages from the distribution's own Prosody config are harmless: `mod_posix is loaded ... deprecated` and `Some of your hosts may be missing features`.

| Account | Role |
|---|---|
| `alice` | the person using our client |
| `bob` | a second person: views the UIs alice designs for him (designer demo, D-xx tests) |
| `thermo` | thermostat provider bot |
| `poll` | poll provider bot |
| `evil` | malicious provider, for client tests (C-xx) only |
| `mallory` | a stranger (no subscription), for authorization tests |

## 3. Check that everything works

```bash
cd ~/xmpuhi
bash scripts/run-tests.sh      # builds everything and runs every suite, about 5 minutes; ends with ALL PASSED
```

The client tests open client windows for a few seconds each: leave them alone until the end. They need a display, so run the tests from a desktop session (WSLg provides one on Windows). Without a display the script warns that those suites are skipped.

Next: [STARTUP.md](STARTUP.md), how to start the bots and the client and try the two demos.

## Troubleshooting the setup

| Message | Cause and fix |
|---|---|
| `git@github.com: Permission denied (publickey)` | Cloned over SSH without an SSH key on GitHub. Use the HTTPS address from [step 1](#1-get-the-code). |
| `The token '&&' is not a valid statement separator` | The command was typed in PowerShell. Run it in the Ubuntu terminal. |
| `execvpe(/bin/bash) failed: No such file or directory` | Typed in PowerShell, and WSL's default Linux is not Ubuntu (often `docker-desktop`). In PowerShell: `wsl --set-default Ubuntu`. Then open the Ubuntu terminal and run the command there. |
| `There is no distribution with the supplied name` | Ubuntu is not installed yet: `wsl --install -d Ubuntu` in PowerShell. |
| `wsl: command not found` | `wsl` is a Windows command: run it in PowerShell, not in Ubuntu. |
| `ERROR: don't run this with sudo` | Run `bash scripts/setup.sh` without `sudo`. |
| `... is not writable by ...` | An earlier run with `sudo` left files that belong to root. Run the `chown` command the message prints, then the setup again. |
| `Operation not permitted: '.../xmpuhi_bots.egg-info/...'` | A checkout older than this guide, on a Windows drive. `git pull`, or clone into the Linux home ([step 1](#1-get-the-code)), and run the setup again. |
| `error: externally-managed-environment` | `pip` was run outside the venv (for example `sudo pip install`). Don't: the setup installs everything into the venv. |
| `No module named 'slixmpp'` (or `'bots'`, `pytest`) | The venv is not active in this terminal: `source ~/.venvs/xmpuhi/bin/activate`. Still failing? Run the setup again (step 5 installs them). |
| `XMPUHI_ALICE_PASSWORD is not set (looked in ...)` | No `.env` in the repo the program runs from. Run the setup in that repo. |
| `package installation failed` | The last lines of the package log are shown above the message. Usual causes: another package manager is still running (wait and retry), or a broken third-party repository. |
| `vendor/uxmpp is empty ... ZIP download` | Clone with git ([step 1](#1-get-the-code)); a ZIP has no submodules. |
| `echo $DISPLAY` prints nothing (Windows) | In PowerShell: `wsl --update`, then `wsl --shutdown`, then open Ubuntu again. |

Problems after the setup (login errors, missing UI badge, windows not appearing) are covered in [STARTUP.md §7](STARTUP.md#7-troubleshooting).

## What the script does, by hand

For reference, for other distributions, or when a step of the script fails. Run these from the repo folder.

### Packages

| Distribution | Command |
|---|---|
| Debian, Ubuntu | `sudo apt install -y git fpc lazarus libgtk2.0-dev prosody openssl ca-certificates python3-venv python3-pip` |
| Fedora (untested) | `sudo dnf install -y git fpc lazarus gtk2-devel prosody openssl ca-certificates python3 python3-pip` |
| Arch (untested) | `sudo pacman -S --needed git fpc lazarus gtk2 prosody openssl ca-certificates python python-pip` |

Elsewhere you need: git, Free Pascal, Lazarus (for `lazbuild`), the GTK2 development files, Prosody, OpenSSL, CA certificates, and Python 3.10 or newer with `venv` and `pip`. Gajim is optional.

### Certificates

Verification stays on; never turn it off to "make it work".

```bash
bash scripts/make-dev-certs.sh localhost server/certs
# Debian, Ubuntu:
sudo install -m 644 server/certs/dev-ca.crt /usr/local/share/ca-certificates/xmpuhi-dev-ca.crt
sudo update-ca-certificates
# Fedora: /etc/pki/ca-trust/source/anchors/   Arch: /etc/ca-certificates/trust-source/anchors/
#   sudo install -D -m 644 server/certs/dev-ca.crt <that folder>/xmpuhi-dev-ca.crt && sudo update-ca-trust
```

### Prosody

```bash
sudo install -m 644 server/certs/localhost.crt /etc/prosody/certs/localhost.crt
sudo install -m 640 -o root -g prosody server/certs/localhost.key /etc/prosody/certs/localhost.key
sudo install -m 644 server/prosody/xmpuhi.cfg.lua /etc/prosody/conf.d/xmpuhi.cfg.lua
sudo systemctl restart prosody      # without systemd: sudo service prosody restart  (or: sudo prosodyctl restart)
sudo prosodyctl check config
```

`/etc/prosody/prosody.cfg.lua` must contain the line `Include "conf.d/*.cfg.lua"`. Debian and Ubuntu have it; the script adds it where it is missing.

`prosodyctl about` without sudo prints "unable to find the configuration file". That's harmless: the config is only readable by root.

### Accounts

One line per account, with the password also put in `.env` as `XMPUHI_<NAME>_PASSWORD=...`:

```bash
sudo prosodyctl register alice localhost "$(grep ^XMPUHI_ALICE_PASSWORD= .env | cut -d= -f2-)"
```

### Python

```bash
python3 -m venv ~/.venvs/xmpuhi
~/.venvs/xmpuhi/bin/pip install -e ".[dev]"     # -e matters: the bots then find .env in the repo
```

### Contacts

```bash
~/.venvs/xmpuhi/bin/python scripts/seed_roster.py    # prints "alice <-> thermo@localhost: both" etc.
```

## Other checks

**uxmpp alone (login spike).** Logs in with uxmpp over TLS 1.3 and prints every stanza, with passwords redacted:

```bash
cd ~/xmpuhi/tests/uxmpp
lazbuild --ws=gtk2 login_spike.lpi
./login_spike alice                  # last line: RESULT: PASS (exit code 0)
```

Exit codes and details: [PROGRESS.md §4](../03-progress/PROGRESS.md#4-regression-check-testsuxmpplogin_spike).

**With another XMPP client.** Log in to `alice@localhost` with Gajim (installed by the script when available) and run `thermo@localhost`'s ad-hoc command. That is the Level-1 fallback (SPEC §3) that any XMPP client can use.
