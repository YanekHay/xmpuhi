# client - xmpuhi desktop client (Free Pascal / Lazarus)

| Folder | Units | Depends on |
|---|---|---|
| `net/` | `XmppLink`: login, roster, presence, `SendIQ` matched by id + `from`, `OnStanza` | `vendor/uxmpp` |
| `services/` | disco + caps cache, BoB (image) cache, ping, version, `service-unavailable` | `net/` |
| `rui/` | `RuiModel`, `RuiParser` (all SPEC §9.1 limits), `RuiSession` (rev/struct, event queue, dirty fields), `interfaces.pas` | **nothing from LCL** |
| `view/` | `MainForm`, `RuiRenderer`, `Level1Form` | LCL, `rui/`, `services/` |
| `tests/` | fpcunit tests for `rui/`, run headless | `rui/` |

Rule: `rui/` must never `uses` an LCL unit (`Forms`, `Controls`, `StdCtrls`, ...). That keeps it testable without a display.

Build (inside WSL): `lazbuild --ws=gtk2 client/xmpuhi.lpi` (the project already searches `rui`, `net`, `view` and `vendor/uxmpp/source{,/tcpsynapse}`). Run: `./xmpuhi` or `./xmpuhi --account=alice`. Unit tests: `cd tests && fpc -Fu../rui -FUlib -FElib ruitests.lpr && lib/ruitests -a`.

`services/` is not a separate folder yet: disco, BoB and ping handling live in `net/xmpplink.pas` and `view/mainform.pas`.
