# Remote UI over XMPP - Project Plan

**Team:** 2 people. **Intermediate checkpoint:** Wednesday 2026-12-09. **Final deadline:** Tuesday 2026-12-15. **Protocol:** see [SPEC.md](../02-spec/SPEC.md). **Setup:** see [SETUP.md](../00-getting-started/SETUP.md). **Progress:** see [PROGRESS.md](../03-progress/PROGRESS.md).

---

## 1. Goal

We'll build a lightweight XMPP desktop client in Free Pascal/Lazarus, on top of the professor's [uxmpp](https://github.com/norayr/uxmpp) library, which we'll modernise and fix along the way. Any contact (a bot, a device, a service) can give the user an interactive control panel through it.

The client finds capable contacts with standard service discovery and entity capabilities. It renders standard XEP-0050/XEP-0004 forms for any provider. For providers that speak our small extension (`urn:xmpuhi:remote-ui:0`), it renders a live UI: a layout of widgets including media, per-widget events, and updates pushed by the provider.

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

Checked against the repo, 2 commits, last updated 2009 plus a Lazarus port. (This is the starting point; U0, U1, U2 and U4 are now fixed, see §4.1.)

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

### 4.1 Progress

Fork: [YanekHay/uxmpp](https://github.com/YanekHay/uxmpp), one commit per fix. U0, U1, U2 and U4 were **merged upstream** on 2026-12-08 as [norayr/uxmpp PR #1](https://github.com/norayr/uxmpp/pull/1) (merge commit `e43a94e`); the submodule is pinned there. U3 and two read fixes found on a public server are on branch `fix/tls-verify` (5 commits), offered upstream as the next pull request; the submodule is pinned to that branch. Each next fix gets its own branch and pull request. Root causes and verification in detail: [PROGRESS.md §3](../03-progress/PROGRESS.md#3-uxmpp-fixes).

Regression check: `tests/uxmpp/login_spike` (headless login, prints the stanza trace; exit 0 = logged in). Build with `lazbuild --ws=gtk2 tests/uxmpp/login_spike.lpi`.

| Item | Reproduced (2026-12-08, Ubuntu 26.04, OpenSSL 3.5.5, Prosody) | Fix | Status |
|---|---|---|---|
| U0 (new) | uxmpp doesn't compile with Lazarus 4.4: `FileExistsUTF8`/`DeleteFileUTF8` not found in `synautil.pas` | Use SysUtils `FileExists`/`DeleteFile` (UTF-8 on Linux), drop `FileUtil` | done |
| U1 | After `<proceed/>`: `ERROR: -2`, then a hang. uxmpp only tries `libssl.so` / `.so.0.9.x`; Ubuntu has `libssl.so.3`. `SSLv23_method` and `SSL_get_peer_certificate` no longer exist. | Add `.3`, `.1.1`, `.1.0.0` to the library versions; fall back to `TLS_method` and `SSL_get1_peer_certificate` | done |
| U2 | TLS handshake OK, then a silent freeze (new stream header never sent). With the client capped at TLS 1.2 (via `OPENSSL_CONF`) login proceeds, so TLS 1.3 is confirmed as the trigger. | Clear `SSL_MODE_AUTO_RETRY`; in `RecvBuffer`, return 0 bytes instead of blocking when only a non-data record (session ticket) was read; min version TLS 1.2 | done: TLS 1.3 login works, TLS 1.2 still works |
| U4 | `<failure><malformed-request/><text>Invalid username or password.` | SASL identity = localpart (RFC 6120 §6.3.8), for PLAIN, DIGEST-MD5 and CRAM-MD5 | done |
| U3 | `VerifyCert` set `SSL_VERIFY_PEER` but loaded no CA, so it was left off: any certificate for any name was accepted | SNI + `SSL_set1_host` against the JID's domain, system CA store + optional `CertCAFile`, readable verify errors; `TXmpp.VerifyCert` on by default | done: `tests/uxmpp/tls_verify_test.sh` 6/6 |
| new | When TLS setup fails, uxmpp reports the error but never disconnects, so the caller hangs | Close the socket after `OnSSLFailed` (-> `OnLogout`), report the error once | done (with U3) |
| new | Public server (nil.am): login stops after bind. The tail of a large TLS record stays decrypted inside OpenSSL while `select()` sees an empty socket. | Also read when `SSL_pending` > 0 | done |
| new | Same server: two stanzas in one read are handed to the parser together, `ParseTags` pops only one, so every later stanza is one step late and `OnLogin` never fires | Pop all queued tags (proper framing still U5) | done |
| U6 | No public way to send or receive any stanza besides the built-in ones | `OnStanza` (with `Handled`), `SendStanza`, `NewID`, `BoundJID`; `SendIQ` matched by id + `from` lives in the client's `XmppLink` | done (`feat/stanza-api`) |
| U7 | uxmpp did not answer disco#info, ping or unknown iqs | Answered in the client's `XmppLink` via `OnStanza` (C-19 verified) | done (client side) |
| new | Freeing `TXmpp` on Linux: SIGSEGV or hang (thread freed while running, socket freed first) | Wait for the thread, serving `Synchronize` | done (`feat/stanza-api`) |
| new | `TXmpp.Create` makes an LCL `TTimer`, so uxmpp fails under the `nogui` widgetset ("No timers available") | Use a non-LCL timer | open (no impact on our GUI client) |
| U5 | `DoOnDebugXML` only processes chunks that contain `<` (chunks without `<` dropped); no buffer cap | Streaming parser + cap | partly: several stanzas per read work; rest open |

---

## 5. Architecture

### 5.1 System

```mermaid
flowchart LR
    subgraph laptop["User's machine (WSL)"]
        client["xmpuhi client<br/>Lazarus / Free Pascal"]
    end
    subgraph server["XMPP server"]
        prosody["Prosody<br/>routes stanzas, roster, auth"]
    end
    subgraph providers["Providers (Python, slixmpp)"]
        thermo["thermostat bot"]
        poll["poll bot"]
        evil["evil bot<br/>(tests only)"]
    end
    gajim["Standard client<br/>e.g. Gajim"]

    client <-->|"TLS 1.3 c2s<br/>Level 1 + Level 2"| prosody
    gajim <-->|"TLS c2s<br/>Level 1 only (XEP-0050)"| prosody
    prosody <--> thermo
    prosody <--> poll
    prosody <--> evil
```

Every connection goes outward to the server. The client and providers never connect to each other directly.

### 5.2 Client internals

```mermaid
flowchart TB
    subgraph view["view/ (LCL)"]
        main["MainForm<br/>login, contact bar, UI host"]
        render["RuiRenderer<br/>model → controls, orient=auto"]
        l1["Level1Form<br/>XEP-0050 runner"]
    end
    subgraph rui["rui/ (no LCL - unit-testable)"]
        parser["RuiParser<br/>XML → model + SPEC §9.1 limits"]
        model["RuiModel<br/>fields, widgets"]
        session["RuiSession<br/>rev/struct, event queue, dirty fields"]
    end
    subgraph services["services/"]
        disco["Disco + caps cache"]
        bob["BoB cache (images)"]
        misc["ping, version,<br/>service-unavailable"]
    end
    subgraph net["net/"]
        link["XmppLink<br/>SendIQ by id+from, OnStanza"]
    end
    uxmpp[("vendor/uxmpp<br/>fork, submodule")]

    main --> render
    main --> l1
    main --> disco
    render --> model
    l1 --> render
    render -- "widget events" --> session
    session -- "patches" --> render
    session --> parser
    parser --> model
    session --> link
    disco --> link
    bob --> link
    misc --> link
    link --> uxmpp
```

**Important:** `rui/` must not depend on LCL. Then the parser and session logic can be unit-tested headless, and the network and UI halves can be built in parallel.

### 5.3 Repository layout

```
client/            Lazarus app (net/, services/, rui/, view/, tests/)
bots/              Python providers (common/, thermostat/, poll/, evil/)
tests/provider/    pytest, P-01 .. P-19, run against the bots
tests/client/      scripted client runs against bots/evil (C-01 .. C-20)
vendor/uxmpp/      git submodule: our uxmpp fork (U1-U10)
server/prosody/    Prosody dev config
scripts/           dev helper scripts (certificates, ...)
tests/uxmpp/       login_spike: headless login regression check for uxmpp
docs/              00-getting-started, 01-plan, 02-spec, 03-progress (later: 04-report)
```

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

The original three-week timeline (9 Nov - 1 Dec) no longer applies: the deadline moved to **15 Dec**, and work started on 8 Dec. Scope is **not** cut (decision of 2026-12-08), so the schedule is compressed:

| Dates | A - Network | B - UI & protocol | Milestone (done when...) |
|---|---|---|---|
| **Tue 8 Dec** ✅ | WSL + Prosody + repo. Fork uxmpp. U0, U1, U2, U4, merged upstream (PR #1). | Plan, SPEC draft 0.1. | uxmpp logs in over **TLS 1.3** ([PROGRESS.md](../03-progress/PROGRESS.md)). |
| **Wed 9 Dec** (checkpoint) | U3 (verified cert, hostname check), disconnect on TLS failure. Upstream PR for U3. | SPEC v0.2 + questions (§11) to the professor. `bots/common` + thermostat: disco, caps, Level-1 command. | Login with **TLS 1.3 and a verified cert**. Gajim runs the thermostat's ad-hoc command. |
| **Thu 10 - Fri 11 Dec** | U5, U6, U7. `net/XmppLink`. MainForm: login, contact bar, caps/disco, UI badge. | Thermostat Level 2 (get-ui, events, pushes). P-01..P-14. RuiModel + RuiParser with all limits (fpcunit). Renderer core widgets + containers. | Thermostat passes P-01..P-14. Parser unit tests green. |
| **Sat 12 - Sun 13 Dec** | RuiSession: events, patches, pushes, rev rules. `bots/evil`, C-01..C-20. | Level1Form. Poll bot (structural updates, table, chart). Image via BoB. `orient="auto"`. P-15..P-19. | **End-to-end demo:** pick the thermostat → UI appears → `+` changes the label → pushed "Saved at" appears. |
| **Mon 14 Dec** | Authorization + offline cleanup. U8. Bug fixing. | Optional sets as time allows. Report. | All MUST tests green. Poll bot works. |
| **Tue 15 Dec** | | | Report + demo video + README. **Submit.** |

**Actual (2026-12-15):** the 10-14 Dec work was done on 14-15 Dec. MUST tier complete: U1-U4, U6, U7 done, U5 partly; thermostat, poll and evil bots; client with Level 1 + Level 2; P-01..P-19 (both bots), C-01..C-20 and the unit tests all green. Not done: optional sets, caps cache, date/time pickers, U8. Status: [PROGRESS.md](../03-progress/PROGRESS.md).

---

## 8. Scope tiers

| Tier | Contents |
|---|---|
| **MUST** (Dec 15) | U1-U7. Level 1 + Level 2 protocol. Core widgets: window, vbox, hbox (+auto), grid, group, tabs, scroll, label, separator, button, progress, image (`cid:`), link, edit, password, textarea, spin, slider, checkbox, switch, dropdown, radio, listbox, checklist. Revision rules, dirty fields, authorization. Thermostat + poll + evil bots. All P-xx and C-xx tests. |
| **SHOULD** | date/time/datetime, combo, jid/jidlist, `#table`, `#chart`, U8, XEP-0115 caps verification + cache |
| **STRETCH** | `#media` (audio/video through an external player), `#remote-media`, `#upload` (XEP-0363), U9 SCRAM, U10 Stream Management, Windows TLS, phone layout testing on Maemo Leste/PinePhone |

The spec defines everything. If a widget isn't implemented, the client simply doesn't advertise its optional set, and the protocol stays correct.

---

## 9. Environment

WSL2 Ubuntu with Prosody, a local CA so certificate verification stays on, and accounts `alice`, `thermo`, `poll`, `evil`, `mallory`. Step by step: [SETUP.md](../00-getting-started/SETUP.md).

The first smoke test is Gajim logging in as `alice` and running the thermostat's ad-hoc command. That proves the Level-1 path before our client exists.

---

## 10. Risks

| Risk | Mitigation |
|---|---|
| ~~TLS 1.3 fix in old Synapse takes longer~~ | Resolved on 8 Dec (U2). |
| LCL layout quirks (`Align` order, autosize) | Use `ChildSizing` panels. Renderer test page with every widget. |
| Two people, one week, big widget list | Tiers (section 8). Optional sets are advertised only when implemented. |
| One teammate blocked on the other | Interfaces agreed on Day 2, stubs, XML fixtures on disk |
| WSLg graphics problems | Fallback: Linux VM, or a teammate's native Linux |

---

## 11. Questions for the professor

1. Is the namespace `urn:xmpuhi:remote-ui:0` (named after our project) OK?
2. Do you want our uxmpp fixes as pull requests on `norayr/uxmpp`? Any preferences on commit style?
3. Is the two-level design (XEP-0050 fallback + our live-UI extension) what you had in mind?
4. Is Linux desktop enough for Dec 15, with phones as future work?
5. Deliverables: spec, code, tests, report, demo video. Any required format or length?
