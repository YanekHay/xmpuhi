# xmpuhi - Remote UI over XMPP

A lightweight XMPP desktop client (Free Pascal / Lazarus, built on a modernised [uxmpp](https://github.com/norayr/uxmpp)). Any contact (a bot, a device, a service) can give the user an interactive control panel through it. The client asks contacts what they support, renders standard XEP-0050 forms for everyone, and renders a live UI for providers that speak our small extension `urn:xmpuhi:remote-ui:0`.

Network Programming course group project (2 people). Intermediate checkpoint **2026-12-09**, final submission **2026-12-15**.

```mermaid
flowchart LR
    client["xmpuhi client<br/>(Lazarus)"] <-->|"TLS 1.3"| prosody["XMPP server<br/>(Prosody)"]
    prosody <--> bot["Provider bot<br/>(Python, slixmpp)"]
```

## Status

| Done | Next |
|---|---|
| Plan and protocol spec | Thermostat bot (Level 1 + Level 2) |
| One-script dev environment (WSL2, Prosody with TLS 1.3, test accounts) | Client: login, contacts, UI renderer, session |
| **uxmpp builds with Lazarus 4.4 and logs in over TLS 1.3** (4 fixes, merged upstream as [norayr/uxmpp PR #1](https://github.com/norayr/uxmpp/pull/1)) | Poll and evil bots, conformance tests |
| **uxmpp verifies the server certificate and hostname** (U3), drops the connection when TLS fails, and logs in to a public server (2 more read fixes); branch `fix/tls-verify`, offered upstream | U5-U7: stanza framing, generic stanza API, correct XMPP entity |

Details, root causes and how to verify: [docs/03-progress/PROGRESS.md](docs/03-progress/PROGRESS.md).

## Documentation

| Doc | What's in it |
|---|---|
| [docs/00-getting-started/SETUP.md](docs/00-getting-started/SETUP.md) | Dev environment: WSL, Prosody, certificates, accounts |
| [docs/00-getting-started/GettingStarted.md](docs/00-getting-started/GettingStarted.md) | Original assignment notes and reference links |
| [docs/01-plan/PLAN.md](docs/01-plan/PLAN.md) | Goal, decisions, uxmpp work list, architecture, work split, timeline |
| [docs/02-spec/SPEC.md](docs/02-spec/SPEC.md) | The protocol: widgets, interaction, errors, security rules, tests |
| [docs/03-progress/PROGRESS.md](docs/03-progress/PROGRESS.md) | What is done and verified: environment, uxmpp fixes, regression check, commits, next steps |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Branches, commits, how spec/code/tests stay in sync, uxmpp workflow |

## Repository layout

| Path | Contents | Language |
|---|---|---|
| [client/](client/) | The desktop client | Free Pascal / Lazarus |
| [vendor/uxmpp/](vendor/uxmpp/) | uxmpp as a git submodule: our fork [YanekHay/uxmpp](https://github.com/YanekHay/uxmpp), pinned to upstream `master` (`e43a94e`) | Free Pascal |
| [bots/](bots/) | Reference providers + the malicious test provider | Python |
| [tests/](tests/) | Conformance tests (P-xx provider, C-xx client) and the uxmpp login check | Python / Pascal |
| [server/](server/) | Prosody development config | Lua |
| [scripts/](scripts/) | `setup-wsl.sh` (whole dev environment), `make-dev-certs.sh` (local CA + certificates) | Bash |

## Quick start

Inside WSL2 Ubuntu:

```bash
git clone --recurse-submodules git@github.com:YanekHay/xmpuhi.git
cd xmpuhi
bash scripts/setup-wsl.sh            # toolchain, Prosody, certs, accounts (.env), venv

# check that uxmpp logs in over TLS 1.3
cd tests/uxmpp
lazbuild --ws=gtk2 login_spike.lpi
./login_spike alice                  # prints the stanza trace, ends with RESULT: PASS
```

Already cloned before the submodule moved to the fork? Run:

```bash
git pull && git submodule sync && git submodule update --init
```

More detail: [SETUP.md](docs/00-getting-started/SETUP.md).
