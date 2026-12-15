# Progress report

What has been built and verified so far, how to check it yourself, and what's next. The plan is in [PLAN.md](../01-plan/PLAN.md), the protocol in [SPEC.md](../02-spec/SPEC.md).

**Last updated:** 2026-12-15. **Intermediate checkpoint:** 2026-12-09. **Final submission:** 2026-12-15.

---

## 1. Status at a glance

| Area | State |
|---|---|
| Plan and protocol spec | Written: [PLAN.md](../01-plan/PLAN.md), [SPEC.md](../02-spec/SPEC.md) (SPEC draft 0.1, with conformance tests P-01..P-19, C-01..C-20, D-01..D-12, K-01..K-06) |
| Repository structure | Done: client / bots / tests / server / scripts / vendor skeleton, contribution rules, editor and line-ending settings |
| Development environment | Done and verified: one script sets up Debian/Ubuntu (native or under WSL2) with FPC, Lazarus, Prosody (TLS 1.3, local CA), the test accounts, a Python venv and the contacts |
| uxmpp: build, TLS, login | **Done and merged upstream.** uxmpp builds with Lazarus 4.4 and logs in over **TLS 1.3** (U0, U1, U2, U4; [norayr/uxmpp PR #1](https://github.com/norayr/uxmpp/pull/1)) |
| uxmpp: certificate verification (U3) | **Done** (branch `fix/tls-verify`, offered upstream): certificate chain and hostname checked against the JID's domain, SNI sent, connection dropped on TLS failure. Logs in to nil.am with verification on |
| uxmpp: stanza API (U6), correct entity (U7) | **Done.** `OnStanza`/`SendStanza`/`NewID`/`BoundJID` in uxmpp; `SendIQ` matched by id and `from`, disco#info, ping, roster pushes and `service-unavailable` in the client's `XmppLink` (§7) |
| uxmpp: framing (U5) | **Partly.** Several stanzas per read are handled (fix on `fix/tls-verify`); chunks without `<` are still dropped and the buffer has no cap |
| Bots (`bots/`) | **Done:** provider framework, thermostat, poll, evil (§7) |
| Client (`client/`) | **Done for the MUST tier:** login, contacts (add, edit, remove, requests; §9), Level-2 renderer, events/patches/pushes, Level-1 fallback (§7) |
| Designer (`client/view/designform`, `net/ruiprovider`) | **Done:** the user designs a UI for one contact; the contact sees it and every edit live (§8). The live view shows what the contact does and can change it (§9) |
| Conformance tests | **All green:** P-01..P-19 on both bots (38), C-01..C-20 (20), D-01..D-12 (11), K-01..K-06 (6), 42 unit tests, 6 TLS cases. One command: `bash scripts/run-tests.sh` |

---

## 2. Development environment

`scripts/setup.sh` sets everything up in one run (it was `setup-wsl.sh`; that name still works). It is idempotent and asks for the sudo password once. Details: [SETUP.md](../00-getting-started/SETUP.md).

| Piece | What the script does |
|---|---|
| Toolchain | `fpc`, `lazarus`, `libgtk2.0-dev` (gtk2 widgetset), `openssl`, `git`, `python3-venv`, `gajim` |
| Certificates | Local CA + `localhost` certificate with SAN (`scripts/make-dev-certs.sh`). The CA is added to the system trust store, so verification stays on everywhere. |
| Prosody | Installs `server/prosody/xmpuhi.cfg.lua`: virtual host `localhost`, encryption required, TLS 1.2 minimum (1.3 negotiated) |
| Accounts | `alice`, `thermo`, `poll`, `evil`, `mallory`, with random passwords written to `.env` (git-ignored) |
| Python | venv in `~/.venvs/xmpuhi` with slixmpp |

Verified on 2026-12-08: Ubuntu 26.04 under WSL2, fpc 3.2.2, lazbuild 4.4, OpenSSL 3.5.5. Prosody serves TLS 1.3 with a certificate that verifies against the dev CA, and all five accounts log in with slixmpp.

---

## 3. uxmpp fixes

uxmpp is the professor's XMPP library ([norayr/uxmpp](https://github.com/norayr/uxmpp)). We use it as a git submodule in `vendor/uxmpp`, pointing at our fork [YanekHay/uxmpp](https://github.com/YanekHay/uxmpp). The fixes were made one commit per fix on branch `fix/openssl3-tls13-login`, offered upstream, and **merged into `norayr/uxmpp` master** on 2026-12-08 as [norayr/uxmpp PR #1](https://github.com/norayr/uxmpp/pull/1) (merge commit `e43a94e`). The submodule is pinned to that merge commit.

Out of the box, on a current Linux, uxmpp failed in four different places before a user could log in:

```mermaid
flowchart LR
    build["Build"] -->|"U0: did not compile"| tls["Load OpenSSL"]
    tls -->|"U1: libssl.so.3 not found"| hs["TLS 1.3 session"]
    hs -->|"U2: froze after handshake"| sasl["SASL login"]
    sasl -->|"U4: rejected by server"| ok["Logged in"]
```

### U0: uxmpp did not compile (commit `d9a8e3b`)

- **Symptom:** `synautil.pas`: `Identifier not found "FileExistsUTF8"` under Lazarus 4.4.
- **Cause:** Lazarus removed the UTF-8 helpers from `FileUtil`; FPC 3's own `FileExists`/`DeleteFile` are UTF-8 aware.
- **Fix:** use `SysUtils.FileExists` / `DeleteFile` and drop the `FileUtil` dependency from the unit.

### U1: OpenSSL never loaded (commit `cb9c81f`)

- **Symptom:** the server answers STARTTLS with `<proceed/>`, then uxmpp reports `ERROR: -2` and hangs.
- **Cause:** uxmpp only looked for `libssl.so` and `libssl.so.0.9.x`; Ubuntu ships `libssl.so.3`. Two functions it needs were also removed or renamed: `SSLv23_method` (gone since OpenSSL 1.1) and `SSL_get_peer_certificate` (renamed in OpenSSL 3).
- **Fix** (`ssl_openssl_lib.pas`): try `.3`, `.1.1`, `.1.0.0` before the old names; fall back to `TLS_method` and `SSL_get1_peer_certificate` when the old symbols are missing. Old OpenSSL versions still find the old symbols, so nothing changes for them.

### U2: the connection froze right after the TLS 1.3 handshake (commit `f32fe36`)

- **Symptom:** the TLS handshake succeeds, then nothing: the new stream header that must follow STARTTLS is never sent.
- **Pinning it down:** with the client capped at TLS 1.2 (an `OPENSSL_CONF` with `MaxProtocol = TLSv1.2`) the same build logged in. So TLS 1.3 is the trigger.
- **Cause:** right after a TLS 1.3 handshake the server sends *session tickets*: TLS records that carry no application data. Since OpenSSL 1.1.1, `SSL_MODE_AUTO_RETRY` is on by default, so `SSL_read` consumes the ticket and then **blocks** waiting for real data. uxmpp reads and writes on one thread, so the stream header queued for sending never leaves, and the server never sends anything else: a deadlock.

```mermaid
sequenceDiagram
    participant T as uxmpp thread
    participant O as OpenSSL
    participant S as Prosody
    T->>S: TLS 1.3 handshake
    S-->>T: handshake done
    S-->>O: NewSessionTicket (no data)
    T->>O: SSL_read
    Note over O: AUTO_RETRY on: ticket consumed, waits for data
    Note over T,S: Stream header still queued on the same thread. Client waits for server, server waits for client.
```

- **Fix** (`ssl_openssl_lib.pas`, `ssl_openssl.pas`):
  - bind `SSL_CTX_ctrl` (the real function behind the `SSL_CTX_set_mode` / `clear_mode` / `set_min_proto_version` macros);
  - in `TSSLOpenSSL.Init`, clear `SSL_MODE_AUTO_RETRY` and set the minimum protocol to TLS 1.2;
  - in `RecvBuffer`, when OpenSSL says "want more data" but nothing is buffered and the socket has nothing to read, return 0 bytes instead of blocking. The thread goes back to its loop, sends the queued stream header, and polls again.

### U4: the server rejected the login (commit `aa5db98`)

- **Symptom:** `<failure><malformed-request/><text>Invalid username or password.</text></failure>` with the correct password.
- **Cause:** uxmpp sent the full JID `alice@localhost` as the SASL user name. RFC 6120 §6.3.8: for XMPP the SASL authentication identity is the **localpart** (`alice`).
- **Fix** (`uxmpp.pas`): new private `TXmpp.SASLUser` returns the part before `@`; PLAIN, DIGEST-MD5 and CRAM-MD5 all use it.

### Result

Rebuilt from the committed code and run on 2026-12-08:

| Account | Login | Bound JID | Result |
|---|---|---|---|
| `alice` | `<success/>` | `alice@localhost/spike` | PASS |
| `thermo` | `<success/>` | `thermo@localhost/spike` | PASS |
| `alice`, client forced to TLS 1.2 | `<success/>` | `alice@localhost/spike` | PASS |

**Real public server:** the same build also logged in to **nil.am** (a public Prosody server, Let's Encrypt certificate) with a team member's own account: STARTTLS, SASL PLAIN `<success/>`, bind `…@nil.am/spike`, session, disco of the server and its components (pubsub, MUC, HTTP upload). nil.am limits pre-login stanzas to 10,000 bytes (`urn:xmpp:stream-limits:0`), a useful data point for U5. Since U3 the certificate is checked too (Let's Encrypt chain from the system store, name `nil.am`); see §3.1.

The full sequence (STARTTLS, TLS 1.3, SASL PLAIN, bind, session, disco, roster, presence) takes about 170 ms. That the session is TLS 1.3 shows in Prosody's offer of the `tls-exporter` channel binding (TLS 1.2 sessions offer `tls-unique`).

### 3.1 U3: certificate verification (2026-12-09)

Before: `VerifyCert` set `SSL_VERIFY_PEER` but loaded no trust anchors, so it had to stay off, and any certificate for any name was accepted. A failed TLS upgrade also left the plain socket open, so the caller waited forever.

```mermaid
sequenceDiagram
    participant C as uxmpp
    participant S as Server
    C->>S: STARTTLS
    S-->>C: proceed
    C->>S: ClientHello (SNI = JID domain)
    S-->>C: certificate chain
    Note over C: chain -> system CA store or CertCAFile<br/>name == JID domain (SSL_set1_host)
    alt valid
        C->>S: new stream, SASL ...
    else invalid
        C--xS: alert, close socket
        Note over C: OnError "TLS failed: ... hostname mismatch (expected x)"<br/>then OnLogout
    end
```

| Layer | Change |
|---|---|
| `ssl_openssl_lib` | Bindings: `SSL_ctrl` (SNI), `SSL_CTX_set_default_verify_paths`, `SSL_set1_host`, `X509_verify_cert_error_string` |
| `blcksock` / `ssl_openssl` | `TCustomSSL.SNIHost`; system CA store when `VerifyCert`; hostname check; readable verify error |
| `tcpsynapse` | `VerifyCert`, `CertCAFile`, `TLSHostName` passed to the socket thread; socket closed on TLS failure, error reported once |
| `uxmpp` | `TXmpp.VerifyCert` (default **on**), `CertCAFile`; host to check = JID domain, not the connect host |

Test: `tests/uxmpp/tls_verify_test.sh` runs `login_spike` against Prosody and against `fake_starttls_server.py` (a one-shot STARTTLS server that presents any certificate):

| Case | Expected | Result |
|---|---|---|
| Prosody, valid certificate | login | PASS |
| Trusted certificate, wrong name | refused, disconnected, `hostname mismatch` | PASS |
| SNI | server sees the JID domain | PASS |
| Self-signed certificate | refused, disconnected | PASS |
| CA not trusted (system store hidden) | refused, disconnected | PASS |
| Same, CA given as `CertCAFile` | login | PASS |

**Two read bugs found on nil.am** (fixed on the same branch). With verification on, nil.am accepted the login and bind, but `OnLogin` never fired:

1. The receive loop read only when `select()` saw bytes on the socket. The tail of a large TLS record was already decrypted inside OpenSSL (`SSL_pending`), invisible to `select()`, so it arrived only with the next server packet. Fix: also read when `SSL_pending` > 0.
2. When two stanzas came in one read, the framing passed both to the XML parser, which queued both, but `ParseTags` popped only one. Every later stanza was then handled one step late; the last disco reply never was, so the roster was never requested. Fix: pop all queued tags. Proper framing remains U5.

After both: local accounts PASS, nil.am PASS (logged in about 2.4 s after connecting, certificate verified).

### Found on the way (open)

| Problem | Plan |
|---|---|
| `TXmpp.Create` creates an LCL `TTimer`, so uxmpp cannot run without a GUI widgetset (`nogui`: "No timers available") | Still open: our client is a GUI app, so it does not block anything; a non-LCL timer would help headless users |
| `DoOnDebugXML` only parses chunks that contain `<`, which confirms U5 (chunks without `<` are dropped) | U5 |
| No DNS SRV lookup, and the stream header's `to` is the *connect host*, not the JID's domain. Works only when the server is reachable at the domain itself (true for nil.am and localhost). | Resolve `_xmpp-client._tcp`; always send the JID domain as `to` |

---

## 4. Regression check: `tests/uxmpp/login_spike`

A small headless program that logs in to the local Prosody as one account and prints every stanza in and out with timestamps. The SASL payload (the base64 password) is redacted.

```bash
cd ~/xmpuhi/tests/uxmpp
lazbuild --ws=gtk2 login_spike.lpi
./login_spike alice 20          # local test account, timeout in seconds
```

Any real account (full JID). The password comes only from an environment variable, never from the command line or a file:

```bash
read -rs XMPUHI_PASSWORD && export XMPUHI_PASSWORD
./login_spike you@nil.am 30
unset XMPUHI_PASSWORD           # on its own line
```

It connects to the JID's domain on port 5222. Certificate verification is always on; there is deliberately no switch to turn it off. Test-only overrides (used by `tls_verify_test.sh`): `XMPUHI_CONNECT_HOST`, `XMPUHI_CONNECT_PORT`, `XMPUHI_CA_FILE` (extra CA, PEM).

TLS verification test (needs the local Prosody and `server/certs/`):

```bash
bash tls_verify_test.sh         # 6 cases, prints PASS/FAIL per case
```

| Exit code | Meaning |
|---|---|
| 0 | logged in (PASS) |
| 1 | disconnected or refused (FAIL), or no password found |
| 2 | no login and no disconnect within the timeout |
| 3 | `TXmpp.Create` raised (e.g. built with `nogui`) |

It reads the account password from `.env` (made by `setup.sh`). It is built with the gtk2 widgetset only because uxmpp still needs an LCL timer; that goes away with U6.

---

## 5. Commits

**uxmpp** (merged upstream via [norayr/uxmpp PR #1](https://github.com/norayr/uxmpp/pull/1), merge commit `e43a94e`):

| Commit | Fix |
|---|---|
| `d9a8e3b` | synautil: build with current Lazarus (U0) |
| `cb9c81f` | ssl_openssl: load OpenSSL 1.1 and 3.x (U1) |
| `f32fe36` | ssl_openssl: fix TLS 1.3 login deadlock, require TLS 1.2+ (U2) |
| `aa5db98` | uxmpp: send only the localpart as SASL authcid (U4) |

**uxmpp** (branch `fix/tls-verify`, offered upstream as the next pull request):

| Commit | Fix |
|---|---|
| `302cf94` | ssl_openssl: verify server certificate and hostname, send SNI (U3) |
| `30e5cc9` | tcpsynapse: pass TLS settings, drop the connection if TLS fails (U3) |
| `7e3f3d1` | uxmpp: verify the server certificate by default (U3) |
| `bd9628c` | tcpsynapse: read data OpenSSL has already decrypted |
| `7e58498` | uxmpp: handle every stanza in a fragment |

**uxmpp** (branch `feat/stanza-api`, on top of `fix/tls-verify`; the submodule is pinned here):

| Commit | Fix |
|---|---|
| `1375e9c` | uxmpp: generic stanza API: OnStanza, SendStanza, NewID, BoundJID (U6) |
| `c4caab5` | tcpsynapse: wait for the socket thread before freeing it |

**xmpuhi** (`main`):

| Commit | What |
|---|---|
| `a252246` | scripts: one-shot WSL setup |
| `394304c` | tests/uxmpp: headless login spike |
| `8130f3a` | vendor: bump uxmpp to the fix branch; PLAN progress |
| `9521a02` | vendor: submodule points at the fork |
| `7f6c803` | docs: progress report, README status, compressed timeline |
| `63bd42f` | tests/uxmpp: login_spike works with any real account |
| `bbd4542` | vendor: uxmpp fixes merged upstream (PR #1) |
| `55baea9` | tests/uxmpp: TLS certificate verification test |
| `156e8fe` | vendor: uxmpp verifies certificates (U3), two read fixes |
| `4e1f0c7` | bots: provider framework and thermostat bot (Level 1 + Level 2) |
| `73ca304` | client: remote-UI client (login, contacts, renderer, session) |
| `f6e8a01` | bots: poll bot (structural updates); provider tests run on both bots |
| `5b28074` | bots, tests: evil bot and client conformance tests C-01..C-20 |
| `da225c7` | client: Level 1 fallback (XEP-0050 ad-hoc commands) |

---

## 6. Next steps (after submission)

1. **U5 properly:** replace uxmpp's hand-written framing with a streaming parser; keep chunks without `<`; cap the buffer.
2. Optional widget sets: `#table`, `#chart` (TAChart), then `#media`; XEP-0115 caps cache; date/time pickers.
3. Non-LCL timer in uxmpp, so it runs headless.
4. Offer `fix/tls-verify` and `feat/stanza-api` upstream (one pull request each).

---

## 7. Bots, client and tests (2026-12-14 / 15)

```mermaid
flowchart LR
    subgraph client["client (Lazarus)"]
        view["view/: MainForm, RuiRenderer"] --> rui["rui/: parser, session, image checks<br/>(no LCL, unit-tested)"]
        view --> net["net/XmppLink"]
        net --> ux["vendor/uxmpp<br/>OnStanza / SendStanza"]
    end
    ux <-->|"TLS 1.3, verified cert"| prosody["Prosody"]
    prosody <--> thermo["bots.thermostat"]
    prosody <--> poll["bots.poll"]
    prosody <--> evil["bots.evil (tests)"]
```

### Bots (`bots/`, Python + slixmpp)

| Part | What it does |
|---|---|
| `common/ui.py` | Fields + layout tree -> `<ui>`; diff of two UIs -> `<patch>` operations, or "structure changed" -> full `<ui>` |
| `common/validate.py` | SPEC 10.2 in order: unknown-widget, bad-event, read-only, too-long, not-an-option, not-boolean, datatype, out-of-range, duplicate, unknown-field. All values checked before any is applied |
| `common/provider.py` | Disco features + UI list, get-ui / event / close, sessions bound to the full JID, rev/struct, pushes (`headline` + `no-store`), offline -> session gone, idle timeout, flood -> `resource-constraint`, allow-list or mutual subscription, Level-1 commands with the same fields |
| `thermostat` | Shared device state: slider, +/- buttons, note, eco, room, hidden + fixed fields, a gauge image via BoB; simulated room temperature (value pushes); "Saved at" push |
| `poll` | Question -> vote -> results: a new `<ui>` (structural update); "Next question" pushes a new structure to every open session |
| `evil` | One UI node per C-xx case, plus a spoofing second resource and pushes from `mallory` (not in the roster) |

### Client (`client/`, Free Pascal + LCL)

| Unit | What it does |
|---|---|
| `rui/ruiparser` | Every SPEC 9.1 limit; closed element/attribute lists; enum values; widget/field-type table; one id/var namespace; URI schemes; no DTD. A rejected UI is never partly built |
| `rui/ruisession` | Revision rules (old -> ignore, next -> apply, gap -> re-fetch), dirty fields kept while focused, one event in flight with change events merged |
| `rui/ruiimage` | PNG/JPEG/GIF size and pixel dimensions read from the header **before** decoding |
| `net/xmpplink` | Login (verification always on), roster, presence, `SendIQ` matched by id **and** `from`, answers disco#info / ping / roster pushes, `service-unavailable` for anything else |
| `view/ruirenderer` | Core widgets via the Appendix A mapping; captions are plain text (`ShowAccelChar` off, `&` doubled); `orient="auto"` |
| `view/mainform` | Contacts from the roster with a "UI" badge (disco), directed presence, get-ui, events, pushes, BoB images, Level-1 fallback; scripted runs: `--account --open --node --event --shot --quit-after --level1` |

Demo screens (scripted runs): the thermostat after "+" (target 21 -> 22 by patch, room temperature by push, gauge from BoB); the poll after voting (whole UI replaced by the results); the Level-1 form of the same thermostat; the evil C-16 case (markup shown literally).

### Found and fixed on the way

| Problem | Fix |
|---|---|
| uxmpp had no way to send or receive any stanza except its built-in ones | U6: `OnStanza`, `SendStanza`, `NewID`, `BoundJID` (`1375e9c`) |
| Closing the client crashed (SIGSEGV) or hung: on Linux the socket thread was freed while still running, and freed its socket first | Wait for the thread, serving `Synchronize` meanwhile (`c4caab5`) |
| Widgets without an `id` (a plain label, a fixed field) were drawn empty | Fill every control at creation, not only keyed ones |
| A 90 KB stanza took ~9 s to arrive | Not the client: Prosody's `mod_limits` throttles the **sender's** upload (~10 kB/s after a burst). The client parses and rejects it in milliseconds |

### Tests

| Suite | Count | Result |
|---|---|---|
| `client/tests/ruitests` (fpcunit, headless) | 42 | pass |
| `tests/provider` P-01..P-19, on thermostat and poll | 38 | pass |
| `tests/client` C-01..C-20 against `bots.evil` (real client, real server) | 20 | pass (C-18 at unit level: it needs keyboard focus) |
| `tests/uxmpp/tls_verify_test.sh` | 6 | pass |
| `tests/uxmpp/login_spike` alice, thermo | 2 | pass |

Run everything: `bash scripts/run-tests.sh`.

---

## 8. Designer: a UI made by hand for one contact (2026-12-15)

The user picks a contact and builds a UI for them in the client. The contact picks the user in their own contact list and sees it, and every edit reaches them while they look at it. Our client is now a provider as well as a viewer.

```mermaid
sequenceDiagram
    participant A as alice (designer, provider)
    participant B as bob (viewer)
    B->>A: disco#info, disco#items node=remote-ui
    A-->>B: item node="design" (only for bob)
    B->>A: get-ui
    A->>B: disco#info (does bob advertise #canvas?)
    A-->>B: ui with a canvas (rev 1)
    Note over A: alice drags a button
    A--)B: patch: set id=button1 x=200 (rev 2)
    Note over A: alice adds a slider
    A--)B: ui (rev 3, struct 3), bob's typed values kept
    B->>A: event source=button1 name=click + values
    A-->>B: result (validated as SPEC 10.2); shown in alice's activity log
```

| Part | What it does |
|---|---|
| Protocol | New optional set `#canvas` (SPEC 4.3, 6.2): a fixed-size `canvas`; its children have `x`, `y` and optional `w`, `h`, all patchable. A move or resize is a patch, so the viewer's input elsewhere is kept |
| `rui/ruidesign` (no LCL) | The design model (8 widget kinds), its `<ui>` XML, the diff of two versions (patch operations, or "structure changed"), loading a saved design, event value checks |
| `net/ruiprovider` | Disco items and `get-ui` only for the contact the design is for, with mutual subscription (else `forbidden`); waits for the viewer's disco#info and serves `#canvas` only to a viewer that advertises it; sessions bound to the full JID with random ids; events validated in SPEC 10.2 order; close, offline, idle and flood handling; edits merged and pushed at most every 150 ms; designs saved per contact and reloaded when the file changes; Level-1 command with the same fields |
| `view/designform` | Palette, canvas with drawn previews (a click selects, it never presses), drag to move, corner grip to resize, 4 px grid, arrow keys, Delete; property panel; live viewer count; the viewer's activity |
| Renderer | `canvas` as a fixed panel, children by `SetBounds`, geometry and title patches; a checkbox's caption follows `text` patches |
| Main form | "Design UI for contact..." button; a contact that lists no UI for us has no badge (every xmpuhi client lists the remote-UI feature); clicking such a contact asks again, so a UI made meanwhile is found |

Screens checked (scripted runs): the designer with 7 widgets; a second client (as thermo) opening alice's UI, every widget at its designed position.

Not tested automatically: mouse dragging in the designer (no X11 automation tool in WSL); moves are covered by D-03 through the same provider path, and by the `MoveIsPatch` unit test.

---

## 9. Live view and contacts (2026-12-15)

**Live view** (`view/liveform`). The designer opens the UI as the contact has it right now, in real controls, and can work in it too.

```mermaid
sequenceDiagram
    participant A as alice (live view)
    participant B as bob (viewer)
    B->>A: event source=edit1 name=change (while typing)
    A-->>B: result
    Note over A: the live view shows bob's text
    Note over A: alice moves the slider
    A--)B: patch: set var=slider1 (rev 2)
    B->>A: event rev=1 with the old slider value (crossed the patch)
    Note over A: alice's slider value stays, the rest of bob's values are taken
```

| Part | What it does |
|---|---|
| Design widgets | Every input has an event with `trigger="change"`. Before, a text field reported only on Enter and a text area never |
| `net/ruiprovider` | Keeps each session's current values; `SetValue` validates a change from our side and pushes it with the next tick; a crossed event does not undo it; the values survive structural edits and a re-fetch |
| `rui/ruidesign` | `SyncDoc` updates the live view's copy in place, so focus and caret stay while both sides work; values that no longer fit the design are dropped |
| Viewer | At least 80 ms between events, so dragging a slider stays under the provider's limit of 20 events per second |

**Contacts** (RFC 6121). Add, edit (name, groups) and remove under the contact list, and a bar to accept or decline requests; before, a request was ignored silently. The client reads the roster itself, only from its own account, with every group, so editing a name does not lose groups. A request is approved without asking only when the user had added that contact. Losing the mutual subscription ends the open UIs of that contact.

Checked with two real clients (screenshots): a change in alice's live view on bob's screen, the request bar, the contact dialog.

Not tested automatically: typing and dragging with a real mouse and keyboard, and pressing a button inside the live view.
