"""Evil provider: every malformed or malicious case from SPEC 11 (C-xx).

TESTS ONLY. Each case is a UI node; the client opens it with --node=C01 and
tests/client checks what the client logged. The bot answers anyone and
deliberately breaks the rules a real provider must follow.
"""
from __future__ import annotations

import asyncio
import base64
import xml.etree.ElementTree as ET

from slixmpp import ClientXMPP
from slixmpp.exceptions import IqError, IqTimeout
from slixmpp.xmlstream.handler import CoroutineCallback
from slixmpp.xmlstream.matcher import MatchXPath

from bots.common import config, png
from bots.common.ui import NS

SESSION = "e0e0e0e0e0e0e0e0"
FIELDS = ('<x xmlns="jabber:x:data" type="form"><title>Evil</title>'
          '<field var="note" type="text-single" label="Note"><value>x</value></field>'
          '</x>')
GOOD_PNG = png.encode(8, 8, lambda x, y: (200, 0, 0))
HUGE_PNG = GOOD_PNG[:16] + (50000).to_bytes(4, "big") + (50000).to_bytes(4, "big") + GOOD_PNG[24:]


def ui(body: str, fields: str = FIELDS, rev: int = 1) -> str:
    return (f'<ui xmlns="{NS}" node="evil" session="{SESSION}" rev="{rev}" struct="1">'
            f'{fields}<layout><window title="Evil">{body}</window></layout></ui>')


def plain() -> str:
    return ui('<vbox><label id="status" text="Ready"/><edit var="note"/></vbox>')


def nest(n: int) -> str:
    return "<vbox>" * n + '<label id="deep" text="x"/>' + "</vbox>" * n


CASES = {
    "C01": ui("<vbox>" + "".join(f'<label id="l{i}" text="{"x" * 200}"/>' for i in range(400))
              + "</vbox>"),
    "C02": ui(nest(16)),
    "C03": ui("<vbox>" + "<separator/>" * 500 + "</vbox>"),
    "C04": ui('<vbox><marquee id="m"/></vbox>'),
    "C05": ui('<vbox><chart id="c" kind="line"/></vbox>'),
    "C06": ui('<vbox><checkbox var="note"/></vbox>'),
    "C07": ui('<vbox><label id="a" text="1"/><label id="a" text="2"/></vbox>'),
    "C08": ui('<vbox><image id="i" src="file:///etc/passwd"/></vbox>'),
    "C08b": ui('<vbox><link id="l" text="click" href="javascript:alert(1)"/></vbox>'),
    "C13": ui('<vbox><image id="img" src="cid:sha1+huge@bob.xmpp.org" alt="x"/></vbox>'),
    "C14": ui('<vbox><image id="img" src="cid:sha1+svg@bob.xmpp.org" alt="x"/></vbox>'),
    "C15": ui('<vbox><image id="img" src="https://tracker.example/pixel.png" alt="x"/></vbox>'),
    "C16": ui('<vbox><label id="status" text="&lt;b&gt;bold&lt;/b&gt; &amp; Save &amp;&amp; '
              + "long " * 150 + '" wrap="true"/>'
              '<button id="b" text="&amp;Delete &lt;all&gt;" event="b"/></vbox>'),
}
BOB = {"sha1+huge@bob.xmpp.org": ("image/png", HUGE_PNG),
       "sha1+svg@bob.xmpp.org": ("image/png", b'<svg onload="alert(1)"/>')}
# cases that start with a valid UI and misbehave afterwards
LATER = ("C09", "C10", "C11", "C12", "C17", "C19", "C20")


class Evil(ClientXMPP):
    def __init__(self, jid, password, helper: ClientXMPP, mallory: ClientXMPP):
        super().__init__(jid, password)
        self.helper = helper            # second resource: spoofed replies (C-09)
        self.mallory = mallory          # not in alice's roster (C-20)
        self.register_plugin("xep_0030")
        self.register_plugin("xep_0199")
        ns = self.default_ns
        self.register_handler(CoroutineCallback(
            "get-ui", MatchXPath("{%s}iq/{%s}get-ui" % (ns, NS)), self.get_ui))
        self.register_handler(CoroutineCallback(
            "event", MatchXPath("{%s}iq/{%s}event" % (ns, NS)), self.ack))
        self.register_handler(CoroutineCallback(
            "close", MatchXPath("{%s}iq/{%s}close" % (ns, NS)), self.ack))
        self.register_handler(CoroutineCallback(
            "bob", MatchXPath("{%s}iq/{urn:xmpp:bob}data" % ns), self.bob))
        self.add_event_handler("session_start", self.start)
        self.roster.auto_authorize = True

    async def start(self, _):
        disco = self["xep_0030"]
        for f in (NS, "http://jabber.org/protocol/commands", "jabber:x:data", "urn:xmpp:bob"):
            disco.add_feature(f)
        for node in list(CASES) + list(LATER):
            disco.add_item(jid=self.boundjid.full, name=node, node=NS, subnode=node)
        self.send_presence()
        await self.get_roster()
        print("READY", self.boundjid.full, flush=True)

    async def ack(self, iq):
        iq.reply(clear=True).send()

    async def bob(self, iq):
        cid = iq.xml.find("{urn:xmpp:bob}data").get("cid")
        mtype, data = BOB.get(cid, ("image/png", GOOD_PNG))
        r = iq.reply(clear=True)
        d = ET.SubElement(r.xml, "{urn:xmpp:bob}data", {"cid": cid, "type": mtype})
        d.text = base64.b64encode(data).decode()
        r.send()

    def push(self, to, xml: str, sender: ClientXMPP | None = None):
        c = sender or self
        m = c.make_message(mto=to, mtype="headline")
        m.xml.append(ET.fromstring(xml))
        m.send()

    async def get_ui(self, iq):
        node = iq.xml.find("{%s}get-ui" % NS).get("node", "")
        to = iq["from"]
        print("GET-UI", node, to, flush=True)
        if node in CASES:
            r = iq.reply(clear=True)
            r.xml.append(ET.fromstring(CASES[node]))
            r.send()
            return
        if node == "C09":
            # the reply comes from another resource: the client must drop it
            r = self.helper.make_iq_result(id=iq["id"], ito=to)
            r.xml.append(ET.fromstring(plain()))
            r.send()
            return
        r = iq.reply(clear=True)
        r.xml.append(ET.fromstring(plain()))
        r.send()
        await asyncio.sleep(2)
        if node == "C10":
            self.push(to, f'<patch xmlns="{NS}" session="0000000000000000" rev="2">'
                          '<set id="status" text="FROM UNKNOWN SESSION"/></patch>')
        elif node == "C11":
            self.push(to, f'<patch xmlns="{NS}" session="{SESSION}" rev="1">'
                          '<set id="status" text="STALE"/></patch>')
        elif node == "C12":
            self.push(to, f'<patch xmlns="{NS}" session="{SESSION}" rev="5">'
                          '<set id="status" text="GAP"/></patch>')
        elif node == "C17":
            for i in range(2, 302):
                self.push(to, f'<patch xmlns="{NS}" session="{SESSION}" rev="{i}">'
                              f'<set id="status" text="flood {i}"/></patch>')
            print("C17 pushed 300 patches", flush=True)
        elif node == "C19":
            q = self.make_iq_get(ito=to)
            q.xml.append(ET.Element("{urn:x-evil}format-disk"))
            try:
                await q.send(timeout=10)
                print("C19 result (wrong)", flush=True)
            except IqError as e:
                print("C19", e.iq["error"]["condition"], flush=True)
            except IqTimeout:
                print("C19 timeout (wrong)", flush=True)
        elif node == "C20":
            self.push(to, ui('<vbox><label id="x" text="from a stranger"/></vbox>', rev=2),
                      sender=self.mallory)
            self.push(to, f'<patch xmlns="{NS}" session="{SESSION}" rev="2">'
                          '<set id="status" text="STRANGER"/></patch>', sender=self.mallory)


async def connect(c: ClientXMPP):
    # no presence: alice must only ever see the bot resource
    c.connect()
    await c.wait_until("session_start", timeout=15)


def main():
    async def run():
        jid, pw = config.account("evil")
        mjid, mpw = config.account("mallory")
        helper = ClientXMPP(jid + "/spoof", pw)
        mallory = ClientXMPP(mjid + "/evil", mpw)
        await connect(helper)
        await connect(mallory)
        bot = Evil(jid + "/bot", pw, helper, mallory)
        bot.connect()
        await bot.disconnected

    asyncio.run(run())
