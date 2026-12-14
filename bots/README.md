# bots - remote-UI providers (Python, slixmpp)

| Package | Purpose | XMPP account |
|---|---|---|
| `bots.common` | Shared base: authorization policy (SPEC §10.1), session store, event validation (SPEC §10.2), Level-1 command helper | - |
| `bots.thermostat` | Core widgets, value pushes, image via BoB | `thermo@localhost` |
| `bots.poll` | Structural updates (a full new `<ui>` per question), radio, progress, table, chart | `poll@localhost` |
| `bots.evil` | Sends every malformed or malicious case from SPEC §11 (C-xx). **Tests only.** | `evil@localhost` |

Run from the repo root with the venv active: `python -m bots.thermostat` (or `bots.poll`, `bots.evil`); `-v` logs XMPP traffic. Each prints `READY <full JID>` once logged in. Who may use a bot: mutual subscription, or the allow-list `XMPUHI_ALLOW` (default `alice@localhost`).

Credentials come from environment variables or `.env` (git-ignored). Never hard-code passwords.
