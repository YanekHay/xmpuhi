# xmpuhi - Remote UI over XMPP

A lightweight XMPP desktop client (Free Pascal / Lazarus, built on a modernised [uxmpp](https://github.com/norayr/uxmpp)). Any contact (a bot, a device, a service) can give the user an interactive control panel through it. The client asks contacts what they support, renders standard XEP-0050 forms for everyone, and renders a live UI for providers that speak our small extension `urn:xmpuhi:remote-ui:0`.

Network Programming course group project (2 people). Intermediate checkpoint **2026-12-09**, final submission **2026-12-15**.

```mermaid
flowchart LR
    client["xmpuhi client<br/>(Lazarus)"] <-->|"TLS 1.3"| prosody["XMPP server<br/>(Prosody)"]
    prosody <--> bot["Provider bot<br/>(Python, slixmpp)"]
```

## Status

Everything in the MUST tier works end to end and is covered by tests (`bash scripts/run-tests.sh`: **ALL PASSED**).

| Part | State |
|---|---|
| uxmpp | Builds with Lazarus 4.4, logs in over **TLS 1.3 with a verified certificate** (local Prosody and the public nil.am). 4 fixes merged upstream ([PR #1](https://github.com/norayr/uxmpp/pull/1)); 7 more on our fork (certificate check, two read bugs, stanza API, thread teardown) |
| Bots | `bots.thermostat` (core widgets, value pushes, BoB image), `bots.poll` (structural updates), `bots.evil` (every malicious case). Level 1 (ad-hoc commands) and Level 2 |
| Client | Login, roster contacts with a UI badge, Level-2 renderer for the core widgets, events, patches, pushes, revision rules, dirty fields, BoB images, Level-1 fallback |
| **Designer** | The user designs a UI **for one contact** in the client (add widgets, drag to move, drag the corner to resize, edit texts/values/ranges/options). The contact picks the user in their contact list and sees it; **every edit reaches them live** (a `<patch>` for moves, sizes, texts and values; a new `<ui>` for added or removed widgets). Their clicks and input show up in the designer. New optional widget set `#canvas` (SPEC 6.2) |
| Tests | 37 client unit tests, **P-01..P-19** on both bots (38), **C-01..C-20** against the evil bot (20), **D-01..D-07** for the designer (7), uxmpp TLS checks (6) |

Not done (SHOULD/STRETCH): optional widget sets `#table`, `#chart`, `#media`, `#upload`; XEP-0115 caps cache; date/time pickers (shown as text fields); uxmpp framing rewrite (U5) and non-LCL timer. Details: [docs/03-progress/PROGRESS.md](docs/03-progress/PROGRESS.md).


## Documentation

| Doc | What's in it |
|---|---|
| [docs/00-getting-started/SETUP.md](docs/00-getting-started/SETUP.md) | Setup on Linux, or on Windows with WSL2: one script for the toolchain, Prosody, certificates, accounts; troubleshooting |
| [docs/00-getting-started/STARTUP.md](docs/00-getting-started/STARTUP.md) | Starting and using it: bots, client, the two demos, the designer, options, troubleshooting |
| [docs/00-getting-started/GettingStarted.md](docs/00-getting-started/GettingStarted.md) | Original assignment notes and reference links |
| [docs/01-plan/PLAN.md](docs/01-plan/PLAN.md) | Goal, decisions, uxmpp work list, architecture, work split, timeline |
| [docs/02-spec/SPEC.md](docs/02-spec/SPEC.md) | The protocol: widgets, interaction, errors, security rules, tests |
| [docs/03-progress/PROGRESS.md](docs/03-progress/PROGRESS.md) | What is done and verified: environment, uxmpp fixes, regression check, commits, next steps |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Branches, commits, how spec/code/tests stay in sync, uxmpp workflow |

## Repository layout

| Path | Contents | Language |
|---|---|---|
| [client/](client/) | The desktop client | Free Pascal / Lazarus |
| [vendor/uxmpp/](vendor/uxmpp/) | uxmpp as a git submodule: our fork [YanekHay/uxmpp](https://github.com/YanekHay/uxmpp), branch `feat/stanza-api` (upstream `master` + our fixes) | Free Pascal |
| [bots/](bots/) | Reference providers + the malicious test provider | Python |
| [tests/](tests/) | Conformance tests (P-xx provider, C-xx client) and the uxmpp login check | Python / Pascal |
| [server/](server/) | Prosody development config | Lua |
| [scripts/](scripts/) | `setup.sh` (whole dev environment), `make-dev-certs.sh` (local CA + certificates), `seed_roster.py` (alice's contacts), `run-tests.sh` (every suite) | Bash / Python |

## Quick start

On Linux (Debian, Ubuntu), or on Windows in the Ubuntu terminal of WSL2 ([SETUP.md §0](docs/00-getting-started/SETUP.md#0-windows-only-wsl2-with-ubuntu) installs it):

```bash
git clone --recurse-submodules https://github.com/YanekHay/xmpuhi.git ~/xmpuhi
cd ~/xmpuhi
bash scripts/setup.sh                # once, as yourself (not sudo): toolchain, Prosody, certs, accounts, venv, contacts
bash scripts/run-tests.sh            # builds everything and runs every suite; ends with ALL PASSED

# the demo: a bot and the client
source ~/.venvs/xmpuhi/bin/activate
python -m bots.thermostat &          # or bots.poll
cd client && lazbuild --ws=gtk2 xmpuhi.lpi
./xmpuhi --account=alice             # logs in; click "thermo@localhost" (UI badge)

# the designer: alice makes a UI for bob, bob sees it (two windows)
./xmpuhi --account=alice             # pick bob@localhost, "Design UI for contact..."
./xmpuhi --account=bob               # click alice@localhost (UI badge): every edit appears live
```

Already cloned before the submodule moved to the fork? Run:

```bash
git pull && git submodule sync && git submodule update --init
```

More detail: [SETUP.md](docs/00-getting-started/SETUP.md) (setup) and [STARTUP.md](docs/00-getting-started/STARTUP.md) (starting and using it, troubleshooting).
