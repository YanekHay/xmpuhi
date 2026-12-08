# Development setup (WSL2 / Ubuntu)

Everything builds and runs **inside WSL**. Open the repo from the WSL side (`\\wsl$\...`, or clone it inside the Linux home), not from `/mnt/d`. Lazarus builds on `/mnt/*` are slow, and file permissions there break `chmod`.

> Status: `scripts/setup-wsl.sh` verified on Ubuntu 26.04 (WSL2) on 2026-12-08: Prosody serves TLS 1.3 with a verified cert, and all five accounts log in. Tools: fpc 3.2.2, lazbuild 4.4, OpenSSL 3.5.
> `prosodyctl about` run without sudo prints "unable to find the configuration file". That's harmless: the config is only readable by root.

**Quick path:** `bash scripts/setup-wsl.sh` does steps 1 and 3-5 in one go. It's idempotent, so it's safe to re-run. It asks for your sudo password once, puts random account passwords in `.env`, and creates the venv in `~/.venvs/xmpuhi` and the symlink `~/xmpuhi` → repo. The steps below explain what it does.

## 1. Packages

```bash
sudo apt update
sudo apt install -y git fpc lazarus libgtk2.0-dev prosody openssl python3-venv
```

## 2. Clone with the uxmpp submodule

```bash
git clone --recurse-submodules git@github.com:YanekHay/xmpuhi.git
cd xmpuhi
# already cloned without it, or cloned before the submodule moved to our fork?
git submodule sync && git submodule update --init
```

## 3. Certificates (local CA, verification stays on)

```bash
bash scripts/make-dev-certs.sh localhost      # -> server/certs/ (git-ignored)
```

`server/certs/dev-ca.crt` is the CA our client and the bots are told to trust. **Never** turn certificate verification off to "make it work".

## 4. Prosody

```bash
sudo cp server/prosody/xmpuhi.cfg.lua /etc/prosody/conf.d/
sudo cp server/certs/localhost.crt server/certs/localhost.key /etc/prosody/certs/
sudo chown root:prosody /etc/prosody/certs/localhost.key
sudo chmod 640 /etc/prosody/certs/localhost.key
sudo prosodyctl check config
sudo systemctl restart prosody      # WSL without systemd: sudo service prosody restart
```

Accounts. Use your own passwords, and keep them in `.env` (git-ignored):

```bash
for u in alice thermo poll evil mallory; do
  sudo prosodyctl register "$u" localhost "change-me-$u"
done
```

| Account | Role |
|---|---|
| `alice` | the human user, logged in with our client |
| `thermo` | thermostat provider |
| `poll` | poll provider |
| `evil` | malicious provider for client tests (C-xx) |
| `mallory` | unauthorized user for provider tests (P-14, P-15) |

## 5. Python bots and tests

```bash
python3 -m venv .venv
. .venv/bin/activate
pip install -e ".[dev]"
pytest            # provider conformance tests (tests/provider)
```

## 6. Check uxmpp: login spike

The first Pascal program to build. It logs in with uxmpp over TLS 1.3 and prints every stanza (passwords redacted):

```bash
cd tests/uxmpp
lazbuild --ws=gtk2 login_spike.lpi     # gtk2: uxmpp still needs an LCL timer (until U6)
./login_spike alice                    # last line: RESULT: PASS (exit code 0)
```

Exit codes and details: [PROGRESS.md §4](../03-progress/PROGRESS.md#4-regression-check-testsuxmpplogin_spike).

## 7. Lazarus client

Open `client/xmpuhi.lpi` in Lazarus, or build from the command line with `lazbuild client/xmpuhi.lpi`. The project file doesn't exist yet; it comes once U5/U6 are done (see PLAN §7).

## 8. Smoke test without our client

Log in to `alice@localhost` with **Gajim**, add `thermo@localhost` as a contact, and run its ad-hoc command. That checks the Level-1 path (SPEC §3) before our client exists.
