# Starting and using xmpuhi

How to run the server, the bots and the client once the environment is set up. Setting the environment up the first time is covered in [SETUP.md](SETUP.md).

Every command runs in a **Linux terminal**, one program per terminal. On Windows that is the Ubuntu terminal of WSL, not PowerShell. `~/xmpuhi` is the link to the repo that `scripts/setup.sh` creates.

## 1. Before you start

`scripts/setup.sh` has done all of this once. After a reboot, only Prosody may need starting.

| Check | Command | Expected |
|---|---|---|
| Prosody is running | `sudo prosodyctl status` | `Prosody is running` (if not: `sudo systemctl start prosody`; without systemd: `sudo service prosody start`) |
| Accounts have passwords | `grep -cE '^XMPUHI_(ALICE\|BOB\|THERMO\|POLL\|EVIL\|MALLORY)_PASSWORD=.' ~/xmpuhi/.env` | `6` |
| Contacts are set up | `cd ~/xmpuhi && python scripts/seed_roster.py` (venv active) | one `... : both` line per contact (safe to run again) |
| Client is built | `cd ~/xmpuhi/client && lazbuild --ws=gtk2 xmpuhi.lpi` | `Linking .../client/xmpuhi` |

Rebuild the client after every code change; `lazbuild` only recompiles what changed.

## 2. The programs

| Program | Start with | Logs in as |
|---|---|---|
| Client (desktop app) | `cd ~/xmpuhi/client && ./xmpuhi --account=NAME` | `NAME@localhost`, password from `.env` |
| Thermostat bot | `cd ~/xmpuhi && python -m bots.thermostat` | `thermo@localhost` |
| Poll bot | `cd ~/xmpuhi && python -m bots.poll` | `poll@localhost` |
| Evil bot (tests only) | `cd ~/xmpuhi && python -m bots.evil` | `evil@localhost` |

- Bots need the venv: run `source ~/.venvs/xmpuhi/bin/activate` once per terminal. A bot prints `READY <full JID>` when it is logged in; `-v` also logs the XMPP traffic. Stop it with Ctrl+C.
- One account can only be used by one program at a time. For example, don't run the thermostat bot and `./xmpuhi --account=thermo` together.
- Without `--account`, the client starts with an empty password: type the JID and password in the top bar and press **Connect**.

## 3. Demo A: a bot provides the UI

```bash
# terminal 1: the provider
cd ~/xmpuhi && source ~/.venvs/xmpuhi/bin/activate
python -m bots.thermostat              # wait for: READY thermo@localhost/...

# terminal 2: the user
cd ~/xmpuhi/client
./xmpuhi --account=alice
```

In the client, contacts that provide a UI show a blue **UI** badge. Click **thermo@localhost** and its panel opens on the right:

- Move the slider or press the buttons: the bot answers, and its live values (temperature, gauge image) keep updating on their own.
- **Close UI** ends the session; the bot is told and forgets it.

Use `python -m bots.poll` instead for the poll: **Vote** shows the results, and **Next question** replaces the whole UI with a new one.

## 4. Demo B: a person designs a UI for another person

Two clients. alice builds a UI for bob, and bob sees it change while she edits.

```bash
# terminal 1: the designer
cd ~/xmpuhi/client && ./xmpuhi --account=alice

# terminal 2: the viewer
cd ~/xmpuhi/client && ./xmpuhi --account=bob
```

**alice (designer):**

1. Select **bob@localhost** in the contact list and press **Design UI for contact...**. The designer window opens.
2. Add widgets from the palette on the left: label, button, text field, text area, checkbox, slider, dropdown, progress bar.
3. On the canvas: drag a widget to move it, drag the small square in its corner to resize it. Arrow keys move the selected widget by 1 px (Shift: 10 px); Delete removes it.
4. The property panel on the right sets the window title and the canvas size, and below them the selected widget's text, position, size, value, range, options, enabled and visible (click a widget to select it). **Delete widget** removes it.
5. The activity list shows what bob does (clicks, submitted values), and the label above it says whether the UI is open on his side (`Live on bob@localhost: 1 window(s)`).

The design is saved automatically, per contact, under `~/.config/xmpuhi/designs/alice@localhost/bob@localhost.xml`, and served whenever alice's client is logged in. Closing the designer window does not stop serving it.

**bob (viewer):**

1. alice shows a **UI** badge in bob's contact list (click her once if the badge is missing; that asks again).
2. Click **alice@localhost**: her design opens. Every edit she makes appears within a moment: moves and text changes without disturbing what bob typed, added or removed widgets as a refreshed UI that keeps his values.

**alice (live view):** press **Open live view** in the designer, or select bob in the contact list and press **Live view**.

- It shows the UI as bob has it now: what he ticks, types (while he types) and drags appears at once. The line at the bottom says what he did last.
- It works both ways: whatever alice changes there changes on bob's screen. When she presses a button, bob gets a note that she did.
- If bob has the UI open in several windows, a list at the top picks one. If he doesn't have it open, the view waits for him.

Only the contact a design was made for can open it, and only with a two-way subscription (`seed_roster.py` sets that up). Anyone else is refused (`forbidden`).

## 5. Contacts

The buttons under the contact list:

- **Add...** takes the address (`name@server`), a name and groups. The contact gets a request; until they answer, the list shows `asked`. UIs work once both sides have accepted.
- **Edit...** changes the name and the groups of the selected contact.
- **Remove** asks first, then removes the contact for both directions and closes the UIs between you. A UI you designed for them is kept on disk and works again if you add them back.

When someone adds you, a yellow bar appears under the list: **Accept** makes you contacts of each other, **Decline** refuses. Selecting a contact also opens their UI if they offer one.

## 6. Client options

| Option / variable | Effect |
|---|---|
| `--account=NAME` | Log in as `NAME@$XMPUHI_HOST` with `XMPUHI_NAME_PASSWORD` from `.env`, at once |
| `--open=JID` | Open that contact's UI as soon as it is found (with `--node=NODE` for one of several) |
| `--design=JID` | Open the designer for that contact after login |
| `--live=JID` | Open the live view as soon as that contact opens the UI you designed (with `--live-set=ID:VALUE`: change one field in it) |
| `--contact=OP:JID[:NAME]` | One contact action after login: `add`, `rename`, `remove`, `accept`, `decline` |
| `--level1` | Use the plain ad-hoc command fallback (XEP-0050) instead of the remote UI |
| `--event=SOURCE:NAME`, `--shot=FILE.png`, `--quit-after=SECONDS` | For scripted runs and tests: send one event, save a screenshot, quit after a time |
| `XMPUHI_HOST` | Server domain for `--account` (default `localhost`) |
| `XMPUHI_JID` | JID pre-filled in the top bar |
| `XMPUHI_CA_FILE` | An extra CA certificate to trust. Verification is always on; there is no switch to turn it off |
| `XMPUHI_DESIGN_DIR` | Where designs are stored (default `~/.config/xmpuhi/designs`) |

## 7. Run the tests

```bash
cd ~/xmpuhi && bash scripts/run-tests.sh      # all builds and suites, several minutes; ends with ALL PASSED
```

The suites one by one are listed in [tests/README.md](../../tests/README.md). Don't run a bot or a client by hand at the same time: the tests log in with the same accounts. The client tests open client windows for a few seconds each; leave them alone until the end.

## 8. Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `error: Failure: malformed-request` right after `connecting` | No password for that account in `.env`, so an empty one was sent. Run `bash scripts/setup.sh` (adds missing accounts and passwords, and the contacts). |
| `Failure: not-authorized` | Wrong password: `.env` and the server disagree. Run `bash scripts/setup.sh` again; it sets the server password from `.env`. |
| `connection refused` / nothing happens after `connecting` | Prosody is not running: `sudo systemctl start prosody` (without systemd: `sudo service prosody start`). |
| `TLS failed: certificate verify failed` | The dev CA isn't trusted or the certificate is for another name. Run `bash scripts/setup.sh` again (it installs the CA system-wide). |
| A contact has no **UI** badge | The provider isn't online (bot not started, or the other client not logged in), or there is no design for you. Click the contact to ask again. |
| `forbidden` when opening a UI | No two-way subscription, or (designer) no design for you: run `python scripts/seed_roster.py`. |
| Events or UIs go to the wrong window | The same account is logged in twice (for example the thermostat bot and `--account=thermo`). Stop one of them. |
| `No module named 'bots'` / `'slixmpp'` | The venv is not active in this terminal: `source ~/.venvs/xmpuhi/bin/activate`. |
| The client window doesn't appear | No display in this terminal: `echo $DISPLAY` must print something (`:0` on WSL). On Linux, start it from a terminal of your desktop session. On Windows, run `wsl --update` and then `wsl --shutdown` in PowerShell, and open Ubuntu again. |
| `SOME SUITES FAILED (logs: /tmp/xmpuhi-tests.XXXXXX)` | The full output of every suite is in that folder (`build-*.log`, `provider.log`, `client.log`, ...). |
| One client test (C-xx) fails, and passes when run again | Each case gives the client 7 seconds, which a busy machine can exceed. Run the suite again, or only that case: `python -m pytest tests/client -k C02` (venv active, in `~/xmpuhi`). |
