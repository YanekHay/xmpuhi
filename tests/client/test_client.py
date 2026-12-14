"""Client conformance tests C-01 .. C-20 (SPEC 11), run against bots.evil.

Each case starts the real client (client/xmpuhi, built with lazbuild) as
alice, opens one evil UI node, and checks what the client logged (stdout).
C-18 (dirty focused field) needs keyboard focus and is covered by the unit
test client/tests (TSessionTests.C18_DirtyFocusedKept).

Needs the local Prosody, the seeded roster (scripts/seed_roster.py) and a
display (WSLg). Run: python -m pytest tests/client -v
"""
from __future__ import annotations

import os
import subprocess
import sys

import pytest

from bots.common import config

CLIENT = config.REPO / "client" / "xmpuhi"

pytestmark = pytest.mark.skipif(
    not CLIENT.exists() or not os.environ.get("DISPLAY"),
    reason="needs the built client and a display")


@pytest.fixture(scope="module")
def evil():
    log = open("/tmp/evil-bot.log", "w")
    proc = subprocess.Popen([sys.executable, "-m", "bots.evil"], stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, cwd=str(config.REPO))
    for line in proc.stdout:
        log.write(line)
        if line.startswith("READY"):
            break
    else:
        pytest.fail("evil bot did not start")
    lines: list[str] = []

    import threading

    def pump():
        for line in proc.stdout:
            lines.append(line)
            log.write(line)
            log.flush()

    threading.Thread(target=pump, daemon=True).start()
    yield lines
    proc.terminate()
    proc.wait(timeout=10)
    log.close()


def run_client(node: str, seconds: int = 7, shot: bool = False) -> tuple[int, str]:
    args = [str(CLIENT), "--account=alice", "--open=evil@localhost",
            f"--node={node}", f"--quit-after={seconds}"]
    if shot:                               # note: a shot ends the run 5 s after the UI opens
        args.append(f"--shot=/tmp/xmpuhi-{node}.png")
    r = subprocess.run(args,
                       cwd=str(CLIENT.parent), capture_output=True, text=True,
                       timeout=seconds + 40)
    log = "\n".join(l for l in r.stdout.splitlines() if l.startswith("LOG "))
    return r.returncode, log


def rejected(log: str, reason: str):
    assert "UI rejected" in log and reason in log, log
    assert 'UI "evil" open' not in log, "a rejected UI must never be rendered"


@pytest.mark.parametrize("node,reason", [
    ("C01", "64 KiB"),
    ("C02", "deeper than 16"),
    ("C03", "more than 500 widgets"),
    ("C04", "unknown element <marquee>"),
    ("C05", "was not advertised"),
    ("C06", "cannot show a text-single"),
    ("C07", "duplicate id/var"),
    ("C08", "URI scheme not allowed: file:"),
    ("C08b", "URI scheme not allowed: javascript:"),
    ("C15", "URI scheme not allowed: https:"),
])
def test_rejected_uis(evil, node, reason):
    # C01 is ~90 KB: Prosody throttles the *sender's* upload (mod_limits), so
    # it needs longer to arrive; the client parses it in milliseconds
    rc, log = run_client(node, 25 if node == "C01" else 7)
    assert rc == 0, log
    rejected(log, reason)


def test_c09_spoofed_from_ignored(evil):
    rc, log = run_client("C09")
    assert "dropped reply" in log and "evil@localhost/spoof" in log, log
    assert 'UI "evil" open' not in log


def test_c10_unknown_session_push_ignored(evil):
    rc, log = run_client("C10")
    assert 'UI "evil" open' in log
    assert "dropped push from evil@localhost/bot" in log, log


def test_c11_old_rev_ignored(evil):
    rc, log = run_client("C11")
    assert "ignored patch rev 1 (current 1)" in log, log


def test_c12_rev_gap_refetch(evil):
    before = sum(1 for l in evil if l.startswith("GET-UI"))
    rc, log = run_client("C12")
    assert "revision gap: fetching the UI again" in log, log
    # the re-fetch asks for the node named in the <ui> ("evil"), as it should
    after = sum(1 for l in evil if l.startswith("GET-UI"))
    assert after - before == 2, "the client must send a second get-ui"


def test_c13_huge_image_rejected(evil):
    rc, log = run_client("C13")
    assert "image rejected: image is 50000 x 50000" in log, log


def test_c14_not_an_image_rejected(evil):
    rc, log = run_client("C14")
    assert "image rejected: not a PNG, JPEG or GIF image" in log, log


def test_c16_literal_text_renders(evil):
    rc, log = run_client("C16", shot=True)
    assert rc == 0 and 'UI "evil" open' in log, log    # shown, see /tmp/xmpuhi-C16.png


def test_c17_push_flood(evil):
    rc, log = run_client("C17", seconds=20)
    assert rc == 0, "client must stay responsive and exit normally"
    assert "revision gap" not in log and "ignored patch" not in log, log
    assert "quit" in log


def test_c19_unknown_iq_service_unavailable(evil):
    run_client("C19")
    assert any(l.strip() == "C19 service-unavailable" for l in evil), evil[-5:]


def test_c20_stranger_push_dropped(evil):
    rc, log = run_client("C20")
    assert "dropped push from mallory@localhost/evil" in log, log
