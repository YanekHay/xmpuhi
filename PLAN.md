# Remote UI over XMPP - Project Plan

**Team:** 2 people. **Deadline:** Tuesday 2026-12-01. **Protocol:** see [SPEC.md](SPEC.md). **Background explainer:** [PROJECT-PLAN.md](PROJECT-PLAN.md) (to be moved to `docs/EXPLAINER.md`).

---

## 1. Goal

We'll build a lightweight XMPP desktop client in Free Pascal/Lazarus, on top of the professor's [uxmpp](https://github.com/norayr/uxmpp) library, which we'll modernise and fix along the way. Any contact (a bot, a device, a service) can give the user an interactive control panel through it.

The client finds capable contacts with standard service discovery and entity capabilities. It renders standard XEP-0050/XEP-0004 forms for any provider. For providers that speak our small extension (`urn:x-aua:remote-ui:0`), it renders a live UI: a layout of widgets including media, per-widget events, and updates pushed by the provider.

Everything that already exists as an XEP is reused. Our namespace only adds layout, events, patches and pushes. Both sides validate everything they receive. We also deliver reference providers in Python (slixmpp), a protocol spec, conformance tests, and our uxmpp fixes as upstream pull requests.

---

## 2. Decisions taken

| Topic | Decision |
|---|---|
| Platform | Linux desktop first. Development under WSL2 (WSLg runs Lazarus GUI apps). Phones later: `orient="auto"` and the layout rules keep that door open. |
| Protocol | XEP-first (0030, 0115, 0004, 0122, 0141, 0221, 0231, 0050, 0199, 0334). Our own namespace only for live UI. Level-1 fallback to plain ad-hoc commands. |
| Interaction | Fully interactive: events plus server pushes |
| Network library | Fork of `norayr/uxmpp`. Every fix is a separate, reviewable commit, offered upstream as a PR. |
| TLS | Newest available: TLS 1.3 (minimum 1.2), with certificate and hostname verification. No downgrade workaround. |
| Providers | Python 3 + slixmpp (the maintained successor of SleekXMPP) |
| Server | Prosody, local, inside WSL |

---

## 3. What uxmpp looks like today

Checked against the repo, 2 commits, last updated 2009 plus a Lazarus port:

- `source/uxmpp.pas` (about 1,400 lines). `TXmpp` has chat, rooms, roster, presence and vCard events. `SendCommand(XML)` is **private**, and there is no generic stanza hook.
- `source/tcpsynapse/`: a bundled, old copy of **Synapse** for sockets and OpenSSL.
- `ssl_openssl.pas` creates the TLS context with `SSLv23_method`/`TLSv1_method`. OpenSSL 1.1+ doesn't export `SSLv23_method` any more, and `TLSv1_method` caps TLS at 1.0. Library names don't include `libssl.so.3`.
- `tcpsynapse.pas` `TTCPThread.Execute`: **one thread** both sends queued commands and reads (`CanRead(20)` → `RecvPacket(0)`). If a read blocks, sending blocks too.
- SASL: PLAIN, DIGEST-MD5, CRAM-MD5. No SCRAM.
- `demo/`: a small Lazarus demo app.

---

## 4. uxmpp work (fork → PRs)

Each item: **reproduce it first** (write down the failing trace or test), fix it, prove the fix, commit it alone.

| # | Item | Notes | Priority |
|---|---|---|---|
| U1 | Load modern OpenSSL | Add `TLS_method`/`TLS_client_method`, `libssl.so.3`/`libcrypto.so.3` names; keep the old names as fallback | MUST |
| U2 | TLS 1.3 without freezing | Likely root cause: since OpenSSL 1.1.1, `SSL_MODE_AUTO_RETRY` is on by default. After TLS 1.3 session tickets arrive, `SSL_read` on a blocking socket waits for application data that never comes, and the send queue is stuck behind it on the same thread. Fix: clear `SSL_MODE_AUTO_RETRY` (`SSL_CTX_ctrl(SSL_CTRL_CLEAR_MODE)`) and treat `WANT_READ` as "no data yet", or make the read non-blocking. Set min version 1.2, max 1.3. | MUST |
| U3 | SNI + certificate verification | `SSL_set_tlsext_host_name`, `SSL_VERIFY_PEER`, `SSL_set1_host`, system CA store plus an option to trust one extra CA file (for the local Prosody cert) | MUST |
| U4 | SASL username | Send only the local part (`samvel`, not `samvel@localhost`) | MUST |
| U5 | Stanza framing | Handle several stanzas in one TCP chunk, chunks with no `<`, and stanzas split across chunks. Cap the buffer size (DoS). | MUST |
| U6 | Generic stanza API | `OnStanza` (see every stanza first; return handled/unhandled), public `SendStanza`, `SendIQ(..., callback, timeout)` matched by id **and** `from`, `SendIQReply`/`SendIQError` | MUST |
| U7 | Be a correct XMPP entity | Answer ping, answer disco#info about itself (+ caps in presence), apply roster pushes, `service-unavailable` for unknown iqs | MUST |
| U8 | vCard/avatar crash | The double free reported in the draft. Verify, then fix. | SHOULD |
| U9 | SCRAM-SHA-1 / SCRAM-SHA-256 | Modern SASL. Prosody supports both. | STRETCH |
| U10 | Stream Management (XEP-0198) | Survive short network drops | STRETCH |

Timebox for U1-U3: **3 working days.** If TLS 1.3 isn't fixed by then, temporarily cap at 1.2 behind a flag so the rest of the team isn't blocked, and keep working on U2 alongside.

---

## 5. Architecture

```
client/
  net/        uxmpp fork (git submodule) + XmppSession: login, roster, presence, iq tracker
  services/   Disco + caps cache, BoB cache, ping, version
  rui/        RuiModel      - plain Pascal objects for <ui>, fields, widgets (no LCL!)
              RuiParser     - XML -> model, with ALL limits from SPEC §9.1
              RuiSession    - rev/struct, event queue (1 in flight), patch apply, dirty tracking
  view/       RuiRenderer   - model -> LCL controls, one shared handler, orient=auto
              Level1Form    - XEP-0050 command runner using the same renderer
              MainForm      - login, contact bar (roster + UI badge), UI host panel
bots/
  common/     slixmpp base: auth policy, session store, validation (SPEC §10)
  thermostat/ core widgets, pushes, image via BoB
  poll/       structural updates (new full <ui> per question), radio, progress, table, chart
  evil/       sends every malicious case in SPEC §11 C-xx
tests/
  provider/   pytest, P-01 .. P-19, run against both bots
  client/     fpcunit for RuiParser/RuiSession (headless) + scripted runs against bots/evil
docs/         EXPLAINER.md, setup guide, report
```

**Important:** `rui/` must not depend on LCL. Then the parser and session logic can be unit-tested headless, and the network and UI halves can be built in parallel.

---

## 6. Work split

| | **A - Network** | **B - UI & protocol** |
|---|---|---|
| Owns | uxmpp fork (U1-U8), `net/`, `services/`, `RuiSession`, MainForm shell, `bots/evil`, C-xx tests | SPEC.md, `RuiModel`, `RuiParser`, `RuiRenderer`, Level1Form, `bots/common`, thermostat, poll, P-xx tests |
| Hands over | `IXmppLink` interface: `SendIQ`, `OnPush`, `OnIqRequest` | `TRuiModel` + `TRuiRenderer.Build/ApplyPatch` + `OnWidgetEvent` |

**Day 2:** both agree on these two Pascal interfaces in writing (in `client/rui/interfaces.pas`). After that, each side works against stubs: B renders XML files from disk, and A drives the session with logged traces.

**Shared:** environment setup, demo script, report, video.

---

## 7. Timeline

| Dates | A - Network | B - UI & protocol | Milestone (done when...) |
|---|---|---|---|
| **Mon 9 - Sun 15 Nov** | WSL + Prosody + repo. Fork uxmpp. U1, U2, U3, U4. | Finish SPEC v0.2 and send it to the professor with the questions (§10). `bots/common` + thermostat: disco, caps, Level-1 command, get-ui, events. P-01..P-14. | Our client logs in with **TLS 1.3 and a verified cert**. Thermostat passes P-01..P-14. SPEC sent. |
| **Mon 16 - Sun 22 Nov** | U5, U6, U7. MainForm: login, contact bar, caps/disco, UI badge. RuiSession: get-ui, events, patches, pushes, rev rules. Start `bots/evil`. | RuiModel + RuiParser with all limits (fpcunit). Renderer: core widgets + vbox/hbox/grid/group/tabs/scroll. Level1Form. | **End-to-end demo:** pick the thermostat in the contact bar → UI appears → `+` changes the label → pushed "Saved at" appears. |
| **Mon 23 - Sun 29 Nov** | C-01..C-20 against `bots/evil`. Authorization + offline cleanup (P-15, P-17, P-18). U8. Bug fixing. | Poll bot (structural updates, table, chart). Image via BoB. `orient="auto"`. P-15..P-19. Optional sets as time allows. | All MUST tests green. Resizing re-arranges `orient="auto"` boxes. Poll bot works. |
| **Mon 30 Nov - Tue 1 Dec** | Upstream PRs opened | Report | Report + demo video + README setup guide. **Submit.** |

---

## 8. Scope tiers

| Tier | Contents |
|---|---|
| **MUST** (Dec 1) | U1-U7. Level 1 + Level 2 protocol. Core widgets: window, vbox, hbox (+auto), grid, group, tabs, scroll, label, separator, button, progress, image (`cid:`), link, edit, password, textarea, spin, slider, checkbox, switch, dropdown, radio, listbox, checklist. Revision rules, dirty fields, authorization. Thermostat + poll + evil bots. All P-xx and C-xx tests. |
| **SHOULD** | date/time/datetime, combo, jid/jidlist, `#table`, `#chart`, U8, XEP-0115 caps verification + cache |
| **STRETCH** | `#media` (audio/video through an external player), `#remote-media`, `#upload` (XEP-0363), U9 SCRAM, U10 Stream Management, Windows TLS, phone layout testing on Maemo Leste/PinePhone |

The spec defines everything. If a widget isn't implemented, the client simply doesn't advertise its optional set, and the protocol stays correct.

---

## 9. Environment (WSL2 Ubuntu)

1. `sudo apt install fpc lazarus prosody python3-venv openssl git`
2. Prosody: VirtualHost `localhost`, `c2s_require_encryption = true`, generate the cert, add accounts `alice`, `thermo`, `poll`, `evil`, `mallory`.
3. Make our client trust the local cert (U3: extra CA file option). Never turn verification off.
4. `python3 -m venv .venv && pip install slixmpp pytest`
5. Smoke test: Gajim (or `slixmpp` example client) can log in as `alice` and run the thermostat's ad-hoc command. That proves the Level-1 path before our client exists.

---

## 10. Risks

| Risk | Mitigation |
|---|---|
| TLS 1.3 fix in old Synapse takes longer | Timebox (section 4). Temporary 1.2 flag. Keep U2 going alongside. |
| LCL layout quirks (`Align` order, autosize) | Use `ChildSizing` panels. Renderer test page with every widget. |
| Two people, three weeks, big widget list | Tiers (section 8). Optional sets are advertised only when implemented. |
| One teammate blocked on the other | Interfaces agreed on Day 2, stubs, XML fixtures on disk |
| WSLg graphics problems | Fallback: Linux VM, or a teammate's native Linux |

---

## 11. Questions for the professor

1. Is the namespace `urn:x-aua:remote-ui:0` OK, or should we name it after your project or organisation?
2. Do you want our uxmpp fixes as pull requests on `norayr/uxmpp`? Any preferences on commit style?
3. Is the two-level design (XEP-0050 fallback + our live-UI extension) what you had in mind?
4. Is Linux desktop enough for Dec 1, with phones as future work?
5. Deliverables: spec, code, tests, report, demo video. Any required format or length?
