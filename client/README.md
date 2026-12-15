# client - xmpuhi desktop client (Free Pascal / Lazarus)

| Folder | Units | Depends on |
|---|---|---|
| `net/` | `XmppLink`: login, roster (read and edit), subscriptions, presence, `SendIQ` matched by id + `from`, `OnStanza`. `RuiProvider`: the client as a provider of designed UIs | `vendor/uxmpp`, `rui/` |
| `services/` | disco + caps cache, BoB (image) cache, ping, version, `service-unavailable` | `net/` |
| `rui/` | `RuiModel`, `RuiParser` (all SPEC §9.1 limits), `RuiSession` (rev/struct, event queue, dirty fields), `RuiImage`, `RuiDesign` (a designed UI: to `<ui>`, diff to `<patch>`, value checks) | **nothing from LCL** |
| `view/` | `MainForm`, `RuiRenderer` (incl. `canvas`), `DesignForm` (the designer), `LiveForm` (the contact's open UI, live, both ways), `ContactForm` (add / edit contact) | LCL, `rui/`, `net/` |
| `tests/` | fpcunit tests for `rui/`, run headless | `rui/` |

Rule: `rui/` must never `uses` an LCL unit (`Forms`, `Controls`, `StdCtrls`, ...). That keeps it testable without a display.

Build (Linux, or Ubuntu under WSL2): `lazbuild --ws=gtk2 client/xmpuhi.lpi` (the project already searches `rui`, `net`, `view` and `vendor/uxmpp/source{,/tcpsynapse}`). Run: `./xmpuhi` or `./xmpuhi --account=alice`. Unit tests: `cd tests && fpc -Fu../rui -FUlib -FElib ruitests.lpr && lib/ruitests -a`.

`services/` is not a separate folder yet: disco, BoB and ping handling live in `net/xmpplink.pas` and `view/mainform.pas`.

**Designer.** Select a contact, press **Design UI for contact...**. Palette on the left, canvas in the middle (drag to move, drag the blue corner grip to resize, arrow keys nudge, Shift+arrow 10 px, Delete removes), properties on the right, the contact's activity at the bottom. The contact must be a mutual subscription (`both`). Designs are saved as `<ui>` XML in `~/.config/xmpuhi/designs/<your JID>/<contact>.xml` (or `$XMPUHI_DESIGN_DIR`) and served whenever you are online, also with the window closed. A file edited by hand is reloaded within a second and pushed like an edit. Option `--design=JID` opens the designer at login (with `--shot=FILE.png`: screenshot of it, then quit).
