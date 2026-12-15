# xmpuhi - Remote UI over XMPP

A lightweight XMPP desktop client (Free Pascal / Lazarus, built on a modernised [uxmpp](https://github.com/norayr/uxmpp)). Any contact (a bot, a device, a service) can give the user an interactive control panel through it. The client asks contacts what they support, renders standard XEP-0050 forms for everyone, and renders a live UI for providers that speak our small extension `urn:xmpuhi:remote-ui:0`.

Network Programming course group project (2 people). Intermediate checkpoint **2026-12-09**, final submission **2026-12-15**.

```mermaid
flowchart LR
    client["xmpuhi client<br/>(Lazarus)"] <-->|"TLS 1.3"| prosody["XMPP server<br/>(Prosody)"]
    prosody <--> bot["Provider bot<br/>(Python, slixmpp)"]
```

## Demo videos

Recorded from the real client, bots and server. Red circles are mouse clicks.

### 1. A bot provides the UI

Log in, open the thermostat bot's panel and use it, then vote in the poll bot.

![Video: alice logs in, controls the thermostat bot and votes in the poll bot](docs/media/demo-bots.gif)

[Sharper version with pause and seek (MP4, 56 s)](docs/media/demo-bots.mp4)

### 2. Person to person: design a UI for a contact

Alice builds a UI for Bob and it changes on Bob's screen during the editing. Then both work in it through the live view.

![Video: alice designs a UI for bob, bob uses it, alice joins in through the live view](docs/media/demo-p2p.gif)

[Sharper version with pause and seek (MP4, 73 s)](docs/media/demo-p2p.mp4)

### 3. Contacts: add, accept, edit, remove

![Video: alice adds bob, bob accepts, alice renames and removes bob](docs/media/demo-contacts.gif)

[Sharper version with pause and seek (MP4, 27 s)](docs/media/demo-contacts.mp4)

## Features in pictures

Click a picture to see it full size.

### The main window

![Main window with numbered markers](docs/media/01-main-window.png)

1. Your address (JID).
2. Password. It is only sent over TLS, after the server's certificate was checked; there is no switch to turn that off.
3. Connect / Disconnect.
4. **Close UI** ends the session, and the provider is told.
5. **Design UI for contact...** opens the designer for the selected contact.
6. **Live view** shows the UI you designed as the contact has it open now.
7. Contacts with their names. Grey means offline.
8. The blue **UI** badge: this contact offers a user interface. Click the contact to open it. A grey `cmd` badge means plain commands only (see the fallback below).
9. Add, edit and remove contacts.
10. The contact's UI, drawn with native controls.
11. The latest message. Here the bot explains why it changed the target.
12. Log of what happened.

### What a bot can show: widgets and live values

![Thermostat UI with numbered markers](docs/media/02-bot-widgets.png)

1. Label, also as a heading or small text.
2. Progress bar (here the heating power).
3. Buttons. The bot can disable them, for example at the temperature limit.
4. Slider with a range and step set by the bot.
5. Group with a title.
6. Text field with a length limit and a placeholder.
7. Primary button, shown in bold.
8. Checkbox.
9. Drop-down list.
10. Image, sent over XMPP itself (XEP-0231); no web request is made.
11. Values the bot pushes on its own: status, room temperature and gauge change without a click.

### A UI that changes its structure

![Poll before and after voting, with numbered markers](docs/media/03-bot-structure.png)

1. Radio buttons.
2. Number input as a slider, limited to 1-5.
3. Optional text. What you type is kept while the bot updates other parts.
4. **Vote** sends the whole form.
5. The bot replaces the form with the results.
6. A button can ask for confirmation before its event is sent.

### The designer: make a UI for one contact

![Designer on the left, the contact's client on the right, with numbered markers](docs/media/04-designer.png)

1. Eight widgets to add: label, button, text field, text area, checkbox, slider, progress bar, drop-down.
2. Drag a widget to move it (arrow keys also work).
3. Drag the corner to resize it.
4. Window title and canvas size.
5. Properties of the selected widget: text, position, size, value, range, options, enabled, visible, and **Delete widget**.
6. Activity list: what the contact types, ticks and clicks.
7. Whether the contact has the UI open, and in how many windows.
8. The contact sees the **UI** badge on you.
9. The contact's input is kept while you edit.
10. Every edit appears here within a moment.

Designs are saved per contact and served while you are logged in. Only that contact can open them.

### The live view: work in the same UI together

![Live view on the left, the contact's client on the right, with numbered markers](docs/media/05-live-view.png)

1. The live view is the UI exactly as the contact has it now.
2. Change something here...
3. ...and it changes on the contact's screen. It works the same in the other direction, also while typing or dragging.
4. Press a button here...
5. ...and the contact gets a note that you pressed it.
6. The last action, yours or the contact's.

### Contacts

![Adding a contact, with numbered markers](docs/media/06-contacts.png)

1. **Add...** opens the dialog.
2. The contact's address, and a name of your choice.
3. Groups, separated by commas.
4. `asked`: waiting for the contact's answer.
5. The contact sees who is asking.
6. **Accept** makes you contacts of each other; **Decline** refuses.

![Editing and removing a contact, with numbered markers](docs/media/07-contacts-edit.png)

1. Select a contact and press **Edit...**.
2. Change the name.
3. Change the groups.
4. **Remove** the selected contact.
5. It asks first. Removing works for both sides and closes the UIs between you.

### Fallback and protection

![Level 1 fallback and a refused hostile UI, with numbered markers](docs/media/08-fallback-security.png)

1. Contacts that don't speak our extension still work: the client uses standard ad-hoc commands (XEP-0050). `--level1` forces this mode.
2. The same thermostat as a plain form. The bots offer these commands to other XMPP clients too.
3. A test bot sent a UI that tries to load `file:///etc/passwd`. The client says why it refused it.
4. Nothing of a refused UI is shown, not even parts of it.

The client also refuses oversized or too deeply nested UIs, unknown widgets, `javascript:` links, web images (tracking) and fake or huge images, and it ignores spoofed, outdated or unknown updates. Text is always shown literally, never as markup. These cases are tested against `bots.evil`.

## Status

Everything in the MUST tier works end to end and is covered by tests (`bash scripts/run-tests.sh`: **ALL PASSED**).

| Part | State |
|---|---|
| uxmpp | Builds with Lazarus 4.4, logs in over **TLS 1.3 with a verified certificate** (local Prosody and the public nil.am). 4 fixes merged upstream ([PR #1](https://github.com/norayr/uxmpp/pull/1)); 7 more on our fork (certificate check, two read bugs, stanza API, thread teardown) |
| Bots | `bots.thermostat` (core widgets, value pushes, BoB image), `bots.poll` (structural updates), `bots.evil` (every malicious case). Level 1 (ad-hoc commands) and Level 2 |
| Client | Login, contacts (add, edit, remove, answer requests) with a UI badge, Level-2 renderer for the core widgets, events, patches, pushes, revision rules, dirty fields, BoB images, Level-1 fallback |
| **Designer** | The user designs a UI **for one contact** in the client (add widgets, drag to move, drag the corner to resize, edit texts/values/ranges/options). The contact picks the user in their contact list and sees it; **every edit reaches them live** (a `<patch>` for moves, sizes, texts and values; a new `<ui>` for added or removed widgets). Their clicks and input show up in the designer. New optional widget set `#canvas` (SPEC 6.2) |
| Tests | 42 client unit tests, **P-01..P-19** on both bots (38), **C-01..C-20** against the evil bot (20), **D-01..D-12** for the designer and live view (11), **K-01..K-06** for contacts (6), uxmpp TLS checks (6) |

Not done (SHOULD/STRETCH): optional widget sets `#table`, `#chart`, `#media`, `#upload`; XEP-0115 caps cache; date/time pickers (shown as text fields); uxmpp framing rewrite (U5) and non-LCL timer. Details: [docs/03-progress/PROGRESS.md](docs/03-progress/PROGRESS.md).


## Documentation

| Doc | What's in it |
|---|---|
| [docs/00-getting-started/SETUP.md](docs/00-getting-started/SETUP.md) | Setup on Linux, or on Windows with WSL2: one script for the toolchain, Prosody, certificates, accounts; troubleshooting |
| [docs/00-getting-started/STARTUP.md](docs/00-getting-started/STARTUP.md) | Starting and using it: bots, client, the two demos, the designer, the live view, contacts, options, troubleshooting |
| [docs/00-getting-started/GettingStarted.md](docs/00-getting-started/GettingStarted.md) | Original assignment notes and reference links |
| [docs/01-plan/PLAN.md](docs/01-plan/PLAN.md) | Goal, decisions, uxmpp work list, architecture, work split, timeline |
| [docs/02-spec/SPEC.md](docs/02-spec/SPEC.md) | The protocol: widgets, interaction, errors, security rules, tests |
| [docs/03-progress/PROGRESS.md](docs/03-progress/PROGRESS.md) | What is done and verified: environment, uxmpp fixes, regression check, commits, next steps |
| [docs/media/](docs/media/) | The demo videos and annotated screenshots above |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Branches, commits, how spec/code/tests stay in sync, uxmpp workflow |

## Repository layout

| Path | Contents | Language |
|---|---|---|
| [client/](client/) | The desktop client | Free Pascal / Lazarus |
| [vendor/uxmpp/](vendor/uxmpp/) | uxmpp as a git submodule: our fork [YanekHay/uxmpp](https://github.com/YanekHay/uxmpp), branch `feat/stanza-api` (upstream `master` + our fixes) | Free Pascal |
| [bots/](bots/) | Reference providers + the malicious test provider | Python |
| [tests/](tests/) | Conformance tests (P-xx provider, C-xx client) and the uxmpp login check | Python / Pascal |
| [server/](server/) | Prosody development config | Lua |
| [scripts/](scripts/) | `setup.sh` (whole dev environment), `make-dev-certs.sh` (local CA + certificates), `seed_roster.py` (alice's contacts), `run-tests.sh` (every suite) | Bash / Python |

## Quick start

On Linux (Debian, Ubuntu), or on Windows in the Ubuntu terminal of WSL2 ([SETUP.md §0](docs/00-getting-started/SETUP.md#0-windows-only-wsl2-with-ubuntu) installs it):

```bash
git clone --recurse-submodules https://github.com/YanekHay/xmpuhi.git ~/xmpuhi
cd ~/xmpuhi
bash scripts/setup.sh                # once, as yourself (not sudo): toolchain, Prosody, certs, accounts, venv, contacts
bash scripts/run-tests.sh            # builds everything and runs every suite; ends with ALL PASSED

# the demo: a bot and the client
source ~/.venvs/xmpuhi/bin/activate
python -m bots.thermostat &          # or bots.poll
cd client && lazbuild --ws=gtk2 xmpuhi.lpi
./xmpuhi --account=alice             # logs in; click "thermo@localhost" (UI badge)

# the designer: alice makes a UI for bob, bob sees it (two windows)
./xmpuhi --account=alice             # pick bob@localhost, "Design UI for contact..."
./xmpuhi --account=bob               # click alice@localhost (UI badge): every edit appears live
                                     # alice: "Live view" shows what bob does, and alice can join in
```

Already cloned before the submodule moved to the fork? Run:

```bash
git pull && git submodule sync && git submodule update --init
```

More detail: [SETUP.md](docs/00-getting-started/SETUP.md) (setup) and [STARTUP.md](docs/00-getting-started/STARTUP.md) (starting and using it, troubleshooting).
