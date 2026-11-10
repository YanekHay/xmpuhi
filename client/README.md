# client - xmpuhi desktop client (Free Pascal / Lazarus)

| Folder | Units | Depends on |
|---|---|---|
| `net/` | `XmppLink`: login, roster, presence, `SendIQ` matched by id + `from`, `OnStanza` | `vendor/uxmpp` |
| `services/` | disco + caps cache, BoB (image) cache, ping, version, `service-unavailable` | `net/` |
| `rui/` | `RuiModel`, `RuiParser` (all SPEC §9.1 limits), `RuiSession` (rev/struct, event queue, dirty fields), `interfaces.pas` | **nothing from LCL** |
| `view/` | `MainForm`, `RuiRenderer`, `Level1Form` | LCL, `rui/`, `services/` |
| `tests/` | fpcunit tests for `rui/`, run headless | `rui/` |

Rule: `rui/` must never `uses` an LCL unit (`Forms`, `Controls`, `StdCtrls`, ...). That keeps it testable without a display.

Build (inside WSL): `lazbuild client/xmpuhi.lpi`. Add `vendor/uxmpp/source` and `vendor/uxmpp/source/tcpsynapse` to the project's unit search path (`-Fu`) instead of copying files.
