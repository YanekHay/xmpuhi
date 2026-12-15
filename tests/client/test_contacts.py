"""Contact tests K-01..K-06 (SPEC 11): add, edit and remove contacts, and
answer requests (RFC 6121 sections 2 and 3).

The real client runs as mallory (who has no contacts) with --contact=...,
which calls the same code as the buttons. A scripted client plays bob. Both
rosters are cleaned before and after, so mallory stays a stranger to alice.
"""
from __future__ import annotations

import asyncio
import os
import subprocess
import threading
import time

import pytest
import pytest_asyncio
from slixmpp import ClientXMPP

from bots.common import config

CLIENT = config.REPO / "client" / "xmpuhi"
config.load_env()
pytestmark = [
    pytest.mark.skipif(not CLIENT.exists() or not os.environ.get("DISPLAY")
                       or not os.environ.get("XMPUHI_BOB_PASSWORD"),
                       reason="needs the built client, a display and the bob account"),
    pytest.mark.asyncio(loop_scope="session"),
]


class Person(ClientXMPP):
    """Answers nothing by itself; records subscription presences."""

    def __init__(self, name):
        jid, pw = config.account(name)
        super().__init__(f"{jid}/contacts", pw)
        for r in (self.roster, self.client_roster):
            r.auto_authorize = None
            r.auto_subscribe = False
        self.got: list[tuple[str, str]] = []
        for t in ("subscribe", "subscribed", "unsubscribe", "unsubscribed"):
            self.add_event_handler(f"presence_{t}", lambda p, t=t: self.got.append((p["from"].bare, t)))

    async def start(self):
        self.connect()
        await self.wait_until("session_start", timeout=15)
        await self.get_roster()
        self.send_presence()
        return self

    async def item(self, jid):
        """The server's current roster entry: (subscription, name) or None."""
        iq = self.make_iq_get("jabber:iq:roster")
        r = await iq.send(timeout=10)
        for el in r.xml.iter("{jabber:iq:roster}item"):
            if el.get("jid") == jid:
                return el.get("subscription"), el.get("name")
        return None

    async def forget(self, jid):
        if await self.item(jid):
            iq = self.make_iq_set()
            iq["roster"]["items"] = {jid: {"subscription": "remove"}}
            await iq.send(timeout=10)


async def until(cond, what, lines=(), timeout=12):
    end = time.time() + timeout
    while time.time() < end:
        r = cond()
        if asyncio.iscoroutine(r):
            r = await r
        if r:
            return
        await asyncio.sleep(0.2)
    pytest.fail(f"never happened: {what}\n" + "".join(lines))


class Client:
    def __init__(self, op):
        self.lines: list[str] = []
        self.proc = subprocess.Popen([str(CLIENT), "--account=mallory", f"--contact={op}", "--quit-after=40"],
                                     cwd=str(CLIENT.parent), stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                     text=True)
        threading.Thread(target=lambda: [self.lines.append(x) for x in self.proc.stdout], daemon=True).start()

    def said(self, text):
        return lambda: any(text in x for x in self.lines)

    def __enter__(self):
        return self

    def __exit__(self, *a):
        self.proc.terminate()
        self.proc.wait(timeout=10)


@pytest_asyncio.fixture(loop_scope="session")
async def people():
    bob, mal = await Person("bob").start(), await Person("mallory").start()
    b, m = bob.boundjid.bare, mal.boundjid.bare

    async def clean():
        await mal.forget(b)
        await bob.forget(m)
        bob.send_presence(pto=m, ptype="unsubscribed")     # also an unanswered request
        mal.send_presence(pto=b, ptype="unsubscribed")
        await asyncio.sleep(0.5)
        bob.got.clear()
    await clean()
    yield bob, mal, b, m
    await clean()
    bob.disconnect()
    mal.disconnect()


async def _make_mutual(bob, mal, b, m):
    for x, y in ((bob, m), (mal, b)):
        x.send_presence(pto=y, ptype="subscribe")
        await asyncio.sleep(0.3)
    for x, y in ((bob, m), (mal, b)):
        x.send_presence(pto=y, ptype="subscribed")

    async def both():
        e = await mal.item(b)
        return e and e[0] == "both"
    await until(both, "mutual subscription")


async def test_k01_add(people):
    bob, mal, b, m = people
    with Client(f"add:{b}:Bobby") as c:
        await until(lambda: (m, "subscribe") in bob.got, "bob is asked", c.lines)
        assert await mal.item(b) == ("none", "Bobby")
        bob.send_presence(pto=m, ptype="subscribed")
        bob.send_presence(pto=m, ptype="subscribe")
        # the client added bob itself, so it approves his request without asking
        await until(c.said("are now contacts of each other"), "mutual", c.lines)
        assert await mal.item(b) == ("both", "Bobby")


async def test_k02_edit(people):
    bob, mal, b, m = people
    await _make_mutual(*people)
    with Client(f"rename:{b}:Bob & <Co>") as c:
        async def renamed():
            return await mal.item(b) == ("both", "Bob & <Co>")       # subscription untouched
        await until(renamed, "new name on the server", c.lines)


async def test_k03_remove(people):
    bob, mal, b, m = people
    await _make_mutual(*people)
    with Client(f"remove:{b}") as c:
        await until(c.said(f"contact {b} removed"), "removed in the client", c.lines)
        assert await mal.item(b) is None
        assert (await bob.item(m) or ("none",))[0] == "none"         # both directions ended


async def test_k04_request_accepted(people):
    bob, mal, b, m = people
    bob.send_presence(pto=m, ptype="subscribe")
    with Client(f"accept:{b}") as c:
        await until(lambda: (m, "subscribed") in bob.got, "bob is accepted", c.lines)
        await until(lambda: (m, "subscribe") in bob.got, "and asked back", c.lines)
        assert c.said(f"{b} wants to add you")()


async def test_k05_request_needs_an_answer_and_can_be_declined(people):
    bob, mal, b, m = people
    bob.send_presence(pto=m, ptype="subscribe")
    with Client("none:x") as c:                                      # user does nothing
        await until(c.said(f"{b} wants to add you"), "request shown", c.lines)
        await asyncio.sleep(1.5)
        assert (m, "subscribed") not in bob.got                      # never approved silently
    with Client(f"decline:{b}") as c:
        await until(lambda: (m, "unsubscribed") in bob.got, "declined", c.lines)
        assert (await mal.item(b) or ("none",))[0] == "none"


async def test_k06_bad_address(people):
    with Client("add:bob@localhost/phone") as c:
        await until(c.said("not a contact address"), "refused", c.lines)
