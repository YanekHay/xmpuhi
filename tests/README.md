# tests - conformance tests

Test ids come from [SPEC §11](../docs/02-spec/SPEC.md#11-conformance-tests). Name every test after its id.

| Folder | Ids | Runs against | Tool |
|---|---|---|---|
| `provider/` | P-01 .. P-19 | `bots.thermostat`, `bots.poll` (each test runs on both) | pytest + slixmpp test clients |
| `client/` | C-01 .. C-20 | our client, fed by `bots.evil` | scripted runs + client log assertions |
| `client/test_designer.py` | D-01 .. D-07 | our client as a provider of a designed UI; a slixmpp client plays the contact (bob, or thermo if bob is not set up) | pytest + slixmpp, design file edits stand in for designer edits |
| `client/test_live.py` | D-08 .. D-12 | the live view of a designed UI, read from the client's log | same setup, `--live` and `--live-set` |
| `client/test_contacts.py` | K-01 .. K-06 | our client as mallory, a slixmpp client as bob; both rosters are cleaned before and after. Skipped without the bob account | `--contact=...` |
| `uxmpp/` | - | uxmpp against the local Prosody | `login_spike`: headless login over TLS 1.3, prints the stanza trace. Exit 0 = PASS. `tls_verify_test.sh`: 6 certificate cases (valid, wrong name, SNI, self-signed, untrusted CA, `CertCAFile`) with `fake_starttls_server.py`. Run both after every uxmpp change ([PROGRESS.md §4](../docs/03-progress/PROGRESS.md#4-regression-check-testsuxmpplogin_spike)). |

Unit tests for the client's parser and session logic live in `client/tests/` (fpcunit).

They all need the local Prosody from [SETUP.md](../docs/00-getting-started/SETUP.md) to be running, and the roster from `scripts/seed_roster.py`. The client tests also need the built client and a display (a desktop session; WSLg on Windows). Everything at once: `bash scripts/run-tests.sh`.
