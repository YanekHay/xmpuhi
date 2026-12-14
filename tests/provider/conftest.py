"""Fixtures for provider conformance tests (SPEC 11, P-xx).

The bot runs as a subprocess logged in to the local Prosody; test clients
are real XMPP accounts (alice = authorized, mallory = not).
"""
from __future__ import annotations

import asyncio
import os
import subprocess
import sys
import xml.etree.ElementTree as ET

import pytest
import pytest_asyncio
from slixmpp import ClientXMPP
from slixmpp.exceptions import IqError, IqTimeout
from slixmpp.xmlstream.handler import Callback
from slixmpp.xmlstream.matcher import MatchXPath

from bots.common import config
from bots.common.ui import NS, XDATA, q

STANZAS = "urn:ietf:params:xml:ns:xmpp-stanzas"
BOTS = {"thermostat": ("bots.thermostat", "thermostat"),
        "poll": ("bots.poll", "poll")}


class TestClient(ClientXMPP):
    """A plain XMPP client that speaks the remote-UI protocol by hand."""

    __test__ = False

    def __init__(self, jid, password):
        super().__init__(jid, password)
        self.register_plugin("xep_0030")
        self.register_plugin("xep_0050")
        self.pushes: asyncio.Queue = asyncio.Queue()
        self.register_handler(Callback(
            "rui push", MatchXPath("{%s}message" % self.default_ns), self._on_msg))

    def _on_msg(self, msg):
        for child in msg.xml:
            if child.tag.startswith("{%s}" % NS):
                self.pushes.put_nowait(child)

    async def start(self, to_bot: str):
        self.connect()
        await self.wait_until("session_start", timeout=15)
        self.send_presence()
        self.send_presence(pto=to_bot)            # SPEC 7.1: directed presence
        return self

    async def iq(self, to: str, typ: str, payload: str | ET.Element):
        """Send an iq; return (type, payload-or-error element)."""
        iq = self.make_iq(ito=to, itype=typ)
        iq.xml.append(ET.fromstring(payload) if isinstance(payload, str) else payload)
        try:
            r = await iq.send(timeout=10)
        except IqError as e:
            return "error", e.iq.xml.find("{%s}error" % self.default_ns)
        except IqTimeout:
            return "timeout", None
        kids = list(r.xml)
        return "result", (kids[0] if kids else None)


def error_of(el: ET.Element) -> tuple[str | None, str | None, dict]:
    """(stanza condition, app condition, app attrs) of an <error>."""
    cond = app = None
    attrs = {}
    for c in el:
        if c.tag.startswith("{%s}" % STANZAS) and not c.tag.endswith("}text"):
            cond = c.tag.split("}")[1]
        elif c.tag.startswith("{%s}" % NS):
            app, attrs = c.tag.split("}")[1], dict(c.attrib)
    return cond, app, attrs


class Remote:
    """One open UI session from a test client's point of view."""

    def __init__(self, client: TestClient, bot: str, ui: ET.Element):
        self.c, self.bot, self.ui = client, bot, ui
        self.session = ui.get("session")
        self.rev = int(ui.get("rev"))
        self.struct = int(ui.get("struct"))

    def values(self) -> dict[str, list[str]]:
        out = {}
        for f in self.ui.find(q("x", XDATA)).findall(q("field", XDATA)):
            if f.get("type") != "fixed":
                out[f.get("var")] = [v.text or "" for v in f.findall(q("value", XDATA))]
        return out

    def field_values(self, var):
        return self.values()[var]

    def event_xml(self, source, name, fields=None, rev=None, session=None, extra=()):
        """fields: list of (var, [values]); default = every input field as received."""
        if fields is None:
            fields = list(self.values().items())
        ev = ET.Element(q("event"), {"session": session or self.session,
                                     "rev": str(self.rev if rev is None else rev),
                                     "source": source, "name": name})
        x = ET.SubElement(ev, q("x", XDATA), {"type": "submit"})
        for var, vals in list(fields) + list(extra):
            f = ET.SubElement(x, q("field", XDATA), {"var": var})
            for v in vals:
                ET.SubElement(f, q("value", XDATA)).text = v
        return ev

    async def event(self, source, name, typ="set", **kw):
        t, el = await self.c.iq(self.bot, typ, self.event_xml(source, name, **kw))
        if t == "result" and el is not None and el.tag == q("patch"):
            self.rev = int(el.get("rev"))
        return t, el

    def with_values(self, **over):
        v = self.values()
        for k, val in over.items():
            v[k] = val if isinstance(val, list) else [val]
        return list(v.items())


async def open_ui(c: TestClient, bot: str, node: str | None = None) -> Remote:
    attrs = f' node="{node}"' if node else ""
    t, el = await c.iq(bot, "get", f'<get-ui xmlns="{NS}"{attrs}/>')
    assert t == "result", error_of(el) if el is not None else t
    return Remote(c, bot, el)


@pytest.fixture(scope="session", params=list(BOTS))
def bot(request):
    module, node = BOTS[request.param]
    env = dict(os.environ)
    proc = subprocess.Popen([sys.executable, "-m", module], stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, env=env,
                            cwd=str(config.REPO))
    jid = None
    for line in proc.stdout:
        if line.startswith("READY "):
            jid = line.split()[1]
            break
    if jid is None:
        proc.kill()
        pytest.fail("bot did not start: " + "".join(proc.stdout.readlines()[-20:]))
    yield {"jid": jid, "node": node}
    proc.terminate()
    proc.wait(timeout=10)


async def _client(name, bot, resource=None):
    jid, pw = config.account(name)
    if resource:
        jid += "/" + resource
    c = TestClient(jid, pw)
    await c.start(bot["jid"])
    return c


@pytest_asyncio.fixture(loop_scope="session", scope="session")
async def alice(bot):
    c = await _client("alice", bot, "p1")
    yield c
    c.disconnect()


@pytest_asyncio.fixture(loop_scope="session", scope="session")
async def alice2(bot):
    c = await _client("alice", bot, "p2")
    yield c
    c.disconnect()


@pytest_asyncio.fixture(loop_scope="session", scope="session")
async def mallory(bot):
    c = await _client("mallory", bot, "p1")
    yield c
    c.disconnect()


@pytest.fixture
def new_client(bot):
    return lambda name, res: _client(name, bot, res)
