# Progress report

What has been built and verified so far, how to check it yourself, and what's next. The plan is in [PLAN.md](../01-plan/PLAN.md), the protocol in [SPEC.md](../02-spec/SPEC.md).

**Last updated:** 2026-12-08. **Intermediate checkpoint:** 2026-12-09. **Final submission:** 2026-12-15.

---

## 1. Status at a glance

| Area | State |
|---|---|
| Plan and protocol spec | Written: [PLAN.md](../01-plan/PLAN.md), [SPEC.md](../02-spec/SPEC.md) (SPEC draft 0.1, with conformance tests P-01..P-19, C-01..C-20) |
| Repository structure | Done: client / bots / tests / server / scripts / vendor skeleton, contribution rules, editor and line-ending settings |
| Development environment | Done and verified: one script sets up WSL2 Ubuntu with FPC, Lazarus, Prosody (TLS 1.3, local CA), five test accounts and a Python venv |
| uxmpp: build, TLS, login | **Done and merged upstream.** uxmpp builds with Lazarus 4.4 and logs in over **TLS 1.3** (U0, U1, U2, U4; [norayr/uxmpp PR #1](https://github.com/norayr/uxmpp/pull/1)) |
| uxmpp: certificate verification (U3) | Open: the connection is encrypted but the server certificate is not yet checked |
| uxmpp: framing, stanza API, correct entity (U5-U7) | Open: next |
| Client (`client/`) | Not started: needs U5/U6 |
| Bots (`bots/`) | Not started |
| Conformance tests (`tests/provider`, `tests/client`) | Not started. One regression check exists: `tests/uxmpp/login_spike` |

---

## 2. Development environment

`scripts/setup-wsl.sh` sets everything up in one run. It is idempotent and asks for the sudo password once. Details: [SETUP.md](../00-getting-started/SETUP.md).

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

**Real public server:** the same build also logged in to **nil.am** (a public Prosody server, Let's Encrypt certificate) with a team member's own account: STARTTLS, SASL PLAIN `<success/>`, bind `…@nil.am/spike`, session, disco of the server and its components (pubsub, MUC, HTTP upload). nil.am limits pre-login stanzas to 10,000 bytes (`urn:xmpp:stream-limits:0`), a useful data point for U5. Its certificate was not yet checked by uxmpp (U3 open), which the spike states as a warning.

The full sequence (STARTTLS, TLS 1.3, SASL PLAIN, bind, session, disco, roster, presence) takes about 170 ms. That the session is TLS 1.3 shows in Prosody's offer of the `tls-exporter` channel binding (TLS 1.2 sessions offer `tls-unique`).

### Found on the way (open)

| Problem | Plan |
|---|---|
| When TLS setup fails, uxmpp reports the error but stays connected, so the caller waits forever | Disconnect in `OnSSLFailed` (with U3) |
| `TXmpp.Create` creates an LCL `TTimer`, so uxmpp cannot run without a GUI widgetset (`nogui`: "No timers available") | Replace with a non-LCL timer (with U6) |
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

It connects to the JID's domain on port 5222 and prints a warning while certificate verification (U3) is still open.

| Exit code | Meaning |
|---|---|
| 0 | logged in (PASS) |
| 1 | disconnected or refused (FAIL), or no password found |
| 2 | no login and no disconnect within the timeout |
| 3 | `TXmpp.Create` raised (e.g. built with `nogui`) |

It reads the account password from `.env` (made by `setup-wsl.sh`). It is built with the gtk2 widgetset only because uxmpp still needs an LCL timer; that goes away with U6.

---

## 5. Commits

**uxmpp** (merged upstream via [norayr/uxmpp PR #1](https://github.com/norayr/uxmpp/pull/1), merge commit `e43a94e`):

| Commit | Fix |
|---|---|
| `d9a8e3b` | synautil: build with current Lazarus (U0) |
| `cb9c81f` | ssl_openssl: load OpenSSL 1.1 and 3.x (U1) |
| `f32fe36` | ssl_openssl: fix TLS 1.3 login deadlock, require TLS 1.2+ (U2) |
| `aa5db98` | uxmpp: send only the localpart as SASL authcid (U4) |

**xmpuhi** (`main`):

| Commit | What |
|---|---|
| `a252246` | scripts: one-shot WSL setup |
| `394304c` | tests/uxmpp: headless login spike |
| `8130f3a` | vendor: bump uxmpp to the fix branch; PLAN progress |
| `9521a02` | vendor: submodule points at the fork |
| `7f6c803` | docs: progress report, README status, compressed timeline |

---

## 6. Next steps

In order (timeline: [PLAN §7](../01-plan/PLAN.md#7-timeline)):

1. **U3:** SNI, `SSL_VERIFY_PEER`, hostname check (`SSL_set1_host`), trust the dev CA; disconnect when TLS fails. After this, the PLAN milestone "logs in with TLS 1.3 and a verified certificate" is met.
2. **U5:** stanza framing (several stanzas per chunk, chunks without `<`, stanzas split across chunks, buffer cap).
3. **U6:** `OnStanza`, public `SendStanza`, `SendIQ` with callback and timeout, non-LCL timer.
4. **U7:** answer ping and disco#info, roster pushes, `service-unavailable`.
5. In parallel (teammate B): `bots/common` + thermostat bot, then the client's `rui/` parser and model.
6. Offer U3 (and every later fix) upstream the same way: one branch, one commit per fix, one pull request.
