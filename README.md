# xmpuhi - Remote UI over XMPP

A lightweight XMPP desktop client (Free Pascal / Lazarus, built on a modernised [uxmpp](https://github.com/norayr/uxmpp)). Any contact (a bot, a device, a service) can give the user an interactive control panel through it. The client asks contacts what they support, renders standard XEP-0050 forms for everyone, and renders a live UI for providers that speak our small extension `urn:xmpuhi:remote-ui:0`.

Network Programming course group project. Deadline 2026-12-01.

```mermaid
flowchart LR
    client["xmpuhi client<br/>(Lazarus)"] <-->|"TLS 1.3"| prosody["XMPP server<br/>(Prosody)"]
    prosody <--> bot["Provider bot<br/>(Python, slixmpp)"]
```

## Documentation

| Doc | What's in it |
|---|---|
| [docs/00-getting-started/SETUP.md](docs/00-getting-started/SETUP.md) | Dev environment: WSL, Prosody, certificates, accounts |
| [docs/00-getting-started/GettingStarted.md](docs/00-getting-started/GettingStarted.md) | Original assignment notes and reference links |
| [docs/01-plan/PLAN.md](docs/01-plan/PLAN.md) | Goal, decisions, architecture, work split, timeline |
| [docs/02-spec/SPEC.md](docs/02-spec/SPEC.md) | The protocol: widgets, interaction, errors, security rules, tests |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Branches, commits, how spec/code/tests stay in sync |

## Repository layout

| Path | Contents | Language |
|---|---|---|
| [client/](client/) | The desktop client | Free Pascal / Lazarus |
| [vendor/uxmpp/](vendor/uxmpp/) | uxmpp as a git submodule (our fork with fixes) | Free Pascal |
| [bots/](bots/) | Reference providers + the malicious test provider | Python |
| [tests/](tests/) | Conformance tests (P-xx provider, C-xx client) | Python / Pascal |
| [server/](server/) | Prosody development config | Lua |
| [scripts/](scripts/) | Dev helpers (e.g. local CA + certificates) | Bash |

## Quick start

```bash
git clone --recurse-submodules git@github.com:YanekHay/xmpuhi.git
cd xmpuhi
# then follow docs/00-getting-started/SETUP.md
```

## Status

Planning done. Implementation starts in week 1 (PLAN §7).
