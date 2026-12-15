"""Designer tests D-01..D-07 (SPEC 11): the client as a provider: a UI designed for one contact (client/view/designform,
client/net/ruiprovider).

The real client runs as alice and serves a design from a temporary folder.
A scripted XMPP client plays the contact it was made for (bob if that
account exists, else thermo); mallory plays a stranger. Editing the design
file stands in for editing in the designer window: both go through the same
provider code, which pushes a <patch> for moves/resizes/texts/values and a
new <ui> when widgets are added.

Needs the local Prosody, the seeded roster (scripts/seed_roster.py) and a
display (WSLg). Run: python -m pytest tests/client/test_designer.py -v
"""
from __future__ import annotations

import asyncio
import os
import subprocess
import threading
import time
import xml.etree.ElementTree as ET

import pytest
import pytest_asyncio
from slixmpp import ClientXMPP
from slixmpp.exceptions import IqError, IqTimeout
from slixmpp.xmlstream.handler import Callback
from slixmpp.xmlstream.matcher import MatchXPath

from bots.common import config

CLIENT = config.REPO / "client" / "xmpuhi"
NS = "urn:xmpuhi:remote-ui:0"
XDATA = "jabber:x:data"
CMDS = "http://jabber.org/protocol/commands"
STANZAS = "urn:ietf:params:xml:ns:xmpp-stanzas"

pytestmark = [
    pytest.mark.skipif(not CLIENT.exists() or not os.environ.get("DISPLAY"),
                       reason="needs the built client and a display"),
    pytest.mark.asyncio(loop_scope="session"),     # the XMPP clients live on that loop
]

config.load_env()
VIEWER = "bob" if os.environ.get("XMPUHI_BOB_PASSWORD") else "thermo"


def q(tag, ns=NS):
    return "{%s}%s" % (ns, tag)


def design_xml(button_x=40, extra=""):
    """A design file as the designer saves it (ruidesign.ToXML)."""
    return (
        f'<ui xmlns="{NS}" node="design" session="saved" rev="1" struct="1">'
        f'<x xmlns="{XDATA}" type="form"><title>Lamp &amp; fan</title>'
        '<field var="slider1" label="slider1" type="text-single">'
        '<validate xmlns="http://jabber.org/protocol/xdata-validate" datatype="xs:integer">'
        '<range min="0" max="100"/></validate><value>50</value></field>'
        '<field var="edit1" label="edit1" type="text-single"><value></value></field>'
        '<field var="dropdown1" label="dropdown1" type="list-single">'
        '<option label="Low"><value>Low</value></option>'
        '<option label="High"><value>High</value></option><value>Low</value></field>'
        '</x><layout><window id="win" title="Lamp &amp; fan">'
        '<canvas id="canvas" width="480" height="320">'
        '<label id="label1" text="Living room" x="16" y="16" w="160" h="24"/>'
        f'<button id="button1" text="Toggle" event="click" x="{button_x}" y="60" w="100" h="32"/>'
        '<slider var="slider1" text="" event="change" x="16" y="110" w="200" h="36"/>'
        '<edit var="edit1" text="" placeholder="Note" maxlength="200" trigger="enter" '
        'event="enter" x="16" y="160" w="180" h="30"/>'
        '<dropdown var="dropdown1" text="" event="change" x="16" y="200" w="160" h="30"/>'
        f'{extra}</canvas></window></layout></ui>')


class Viewer(ClientXMPP):
    """The contact the UI was designed for, speaking the protocol by hand."""

    def __init__(self, jid, password, canvas=True):
        super().__init__(jid, password)
        self.register_plugin("xep_0030")
        self.register_plugin("xep_0199")
        if canvas:                                   # SPEC 4.3: optional set
            self.plugin["xep_0030"].add_feature(NS + "#canvas")
        self.pushes: asyncio.Queue = asyncio.Queue()
        self.alice: str | None = None
        self.register_handler(Callback(
            "push", MatchXPath("{%s}message" % self.default_ns), self._on_msg))
        # every presence: uxmpp sends <show>chat</show>, which slixmpp does
        # not report as presence_available
        self.add_event_handler("presence", self._on_presence)

    def _on_msg(self, msg):
        for child in msg.xml:
            if child.tag.startswith("{%s}" % NS):
                self.pushes.put_nowait(child)

    def _on_presence(self, p):
        if (p["from"].bare == config.account("alice")[0] and p["from"].resource
                and p["type"] in ("available", "chat", "away", "xa", "dnd")):
            self.alice = str(p["from"])

    async def iq(self, typ, payload):
        iq = self.make_iq(ito=self.alice, itype=typ)
        iq.xml.append(ET.fromstring(payload) if isinstance(payload, str) else payload)
        try:
            r = await iq.send(timeout=10)
        except IqError as e:
            return "error", e.iq.xml.find("{%s}error" % self.default_ns)
        except IqTimeout:
            return "timeout", None
        kids = list(r.xml)
        return "result", (kids[0] if kids else None)


def error_of(el):
    cond = app = None
    attrs = {}
    for c in el:
        if c.tag.startswith("{%s}" % STANZAS) and not c.tag.endswith("}text"):
            cond = c.tag.split("}")[1]
        elif c.tag.startswith("{%s}" % NS):
            app, attrs = c.tag.split("}")[1], dict(c.attrib)
    return cond, app, attrs


def event(ui_or_session, source, name, fields, rev):
    sess = ui_or_session if isinstance(ui_or_session, str) else ui_or_session.get("session")
    ev = ET.Element(q("event"), {"session": sess, "rev": str(rev), "source": source, "name": name})
    x = ET.SubElement(ev, q("x", XDATA), {"type": "submit"})
    for var, val in fields:
        f = ET.SubElement(x, q("field", XDATA), {"var": var})
        ET.SubElement(f, q("value", XDATA)).text = val
    return ev


@pytest.fixture(scope="module")
def design_file(tmp_path_factory):
    d = tmp_path_factory.mktemp("designs")
    viewer_bare = config.account(VIEWER)[0]
    alice_bare = config.account("alice")[0]
    f = d / alice_bare / f"{viewer_bare}.xml"
    f.parent.mkdir(parents=True)
    f.write_text(design_xml())
    return f


@pytest.fixture(scope="module")
def alice_client(design_file):
    env = dict(os.environ, XMPUHI_DESIGN_DIR=str(design_file.parent.parent))
    proc = subprocess.Popen([str(CLIENT), "--account=alice", "--quit-after=58"],
                            cwd=str(CLIENT.parent), stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, env=env)
    lines: list[str] = []
    threading.Thread(target=lambda: [lines.append(l) for l in proc.stdout], daemon=True).start()
    deadline = time.time() + 20
    while not any("serving 1 designed UI" in l for l in lines):
        assert time.time() < deadline, "client did not load the design:\n" + "".join(lines)
        time.sleep(0.2)
    yield lines
    proc.terminate()
    proc.wait(timeout=10)


async def _login(name, resource, canvas=True):
    jid, pw = config.account(name)
    c = Viewer(f"{jid}/{resource}", pw, canvas=canvas)
    c.connect()
    await c.wait_until("session_start", timeout=15)
    await c.get_roster()          # an "interested resource" (RFC 6121): gets contacts' presence
    c.send_presence()
    return c


@pytest_asyncio.fixture(loop_scope="session", scope="module")
async def viewer(alice_client):
    c = await _login(VIEWER, "d1")
    for _ in range(100):
        if c.alice:
            break
        await asyncio.sleep(0.1)
    assert c.alice, "no presence from alice's client"
    yield c
    c.disconnect()


async def _open(v):
    t, ui = await v.iq("get", f'<get-ui xmlns="{NS}" node="design"/>')
    assert t == "result", error_of(ui) if ui is not None else t
    return ui


def widget(ui, wid):
    for el in ui.iter():
        if el.get("id") == wid or el.get("var") == wid:
            return el
    return None


async def next_push(v, timeout=6):
    return await asyncio.wait_for(v.pushes.get(), timeout)


async def test_d01_listed_only_for_that_contact(viewer):
    t, items = await viewer.iq("get", f'<query xmlns="http://jabber.org/protocol/disco#items" node="{NS}"/>')
    assert t == "result"
    nodes = [i.get("node") for i in items]
    assert nodes == ["design"], nodes
    stranger = await _login("mallory", "d1")
    try:
        stranger.alice = viewer.alice
        t, items = await stranger.iq("get", f'<query xmlns="http://jabber.org/protocol/disco#items" node="{NS}"/>')
        assert t == "result" and len(list(items)) == 0
        t, err = await stranger.iq("get", f'<get-ui xmlns="{NS}"/>')     # SPEC 10.1
        assert t == "error" and error_of(err)[0] == "forbidden"
    finally:
        stranger.disconnect()


async def test_d02_open_shows_the_canvas(viewer):
    ui = await _open(viewer)
    assert ui.get("rev") == "1" and ui.get("struct") == "1"
    canvas = ui.find(q("layout")).find(q("window")).find(q("canvas"))
    assert canvas is not None and canvas.get("width") == "480"
    assert widget(ui, "button1").get("x") == "40"
    assert ui.find(q("layout")).find(q("window")).get("title") == "Lamp & fan"


async def test_d03_edits_are_pushed_live(viewer, design_file):
    ui = await _open(viewer)
    sess = ui.get("session")
    while not viewer.pushes.empty():
        viewer.pushes.get_nowait()
    # move: a patch with only the new position
    design_file.write_text(design_xml(button_x=200))
    p = await next_push(viewer)
    assert p.tag == q("patch") and p.get("session") == sess and p.get("rev") == "2"
    sets = [dict(s.attrib) for s in p.findall(q("set"))]
    assert sets == [{"id": "button1", "x": "200"}], sets
    # add a widget: the structure changed, so a whole new <ui>
    design_file.write_text(design_xml(button_x=200,
                                      extra='<label id="label2" text="New" x="300" y="16" w="80" h="24"/>'))
    u = await next_push(viewer)
    assert u.tag == q("ui") and u.get("rev") == "3" and u.get("struct") == "3"
    assert widget(u, "label2") is not None


async def test_d04_events_validated(viewer, alice_client):
    ui = await _open(viewer)
    rev = int(ui.get("rev"))
    ok = [("slider1", "70"), ("edit1", "hello <b> & co"), ("dropdown1", "High")]
    t, _ = await viewer.iq("set", event(ui, "button1", "click", ok, rev))
    assert t == "result"
    for _ in range(30):
        if any("click on button1" in l and 'edit1="hello <b> & co"' in l for l in alice_client):
            break
        await asyncio.sleep(0.1)
    else:
        pytest.fail("designer did not see the click:\n" + "".join(alice_client[-10:]))

    cases = [
        (event(ui, "button1", "click", [("slider1", "101")], rev), ("not-acceptable", "invalid-value")),
        (event(ui, "button1", "click", [("dropdown1", "Max")], rev), ("not-acceptable", "invalid-value")),
        (event(ui, "button1", "press", [], rev), ("bad-request", "bad-event")),
        (event(ui, "label1", "click", [], rev), ("bad-request", "unknown-widget")),
        (event("00000000deadbeef", "button1", "click", [], rev), ("item-not-found", "unknown-session")),
        (event(ui, "button1", "click", [], 0), ("conflict", "stale-ui")),
    ]
    for ev, want in cases:
        t, err = await viewer.iq("set", ev)
        assert t == "error" and error_of(err)[:2] == want, (ev.attrib, error_of(err))
    t, err = await viewer.iq("get", event(ui, "button1", "click", [], rev))   # SPEC 10.2 step 1
    assert t == "error" and error_of(err)[0] == "bad-request"
    t, err = await viewer.iq("set", event(ui, "button1", "click", [("slider1", "101")], rev))
    assert error_of(err)[2] == {"var": "slider1", "reason": "out-of-range"}


async def test_d05_close_ends_the_session(viewer):
    ui = await _open(viewer)
    t, _ = await viewer.iq("set", f'<close xmlns="{NS}" session="{ui.get("session")}"/>')
    assert t == "result"
    t, err = await viewer.iq("set", event(ui, "button1", "click", [], int(ui.get("rev"))))
    assert error_of(err)[1] == "unknown-session"


async def test_d06_viewer_without_canvas_refused(viewer):
    plain = await _login(VIEWER, "nocanvas", canvas=False)
    try:
        plain.alice = viewer.alice
        t, err = await plain.iq("get", f'<get-ui xmlns="{NS}"/>')       # SPEC 4.3
        assert t == "error" and error_of(err)[0] == "feature-not-implemented"
    finally:
        plain.disconnect()


async def test_d07_level1_command(viewer):
    t, cmd = await viewer.iq("set", f'<command xmlns="{CMDS}" node="design" action="execute"/>')
    assert t == "result" and cmd.get("status") == "executing"
    form = cmd.find(q("x", XDATA))
    assert sorted(f.get("var") for f in form.findall(q("field", XDATA))) == ["dropdown1", "edit1", "slider1"]
    sub = ET.Element(q("command", CMDS), {"node": "design", "action": "complete",
                                         "sessionid": cmd.get("sessionid")})
    x = ET.SubElement(sub, q("x", XDATA), {"type": "submit"})
    f = ET.SubElement(x, q("field", XDATA), {"var": "slider1"})
    ET.SubElement(f, q("value", XDATA)).text = "5"
    t, done = await viewer.iq("set", sub)
    assert t == "result" and done.get("status") == "completed"
