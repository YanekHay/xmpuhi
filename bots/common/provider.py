"""Remote-UI provider base (SPEC sections 4, 7, 8, 10).

A bot subclasses `Provider` and implements:

    NODES = {"thermostat": "Thermostat"}        # node -> name (first = default)
    COMMANDS = {"temp_up": ("Raise temperature", "thermostat", "temp_up")}
    def build_ui(self, node, owner) -> UI        # current UI for this viewer (full JID)
    async def apply(self, node, values, action, sender) -> list[(type, text)]

`apply` gets already validated values. Level-2 events call it with the event
name as `action`, Level-1 commands with None (plain form submit) or the
command's action. After `apply` every open session is re-rendered: the
session that sent the event gets its patch in the iq result, the others get
pushes (SPEC 7.4).
"""
from __future__ import annotations

import asyncio
import logging
import secrets
import sys
import time
import xml.etree.ElementTree as ET
from collections import deque
from dataclasses import dataclass, field

from slixmpp import ClientXMPP, JID
from slixmpp.exceptions import XMPPError
from slixmpp.plugins.xep_0004 import Form
from slixmpp.xmlstream.handler import CoroutineCallback
from slixmpp.xmlstream.matcher import MatchXPath

from . import config
from .ui import NS, UI, XDATA, patch_xml, q
from .validate import Invalid, check_source, check_values

log = logging.getLogger("provider")

STANZAS = "urn:ietf:params:xml:ns:xmpp-stanzas"
HINTS = "urn:xmpp:hints"
ERROR_TYPE = {"forbidden": "auth", "item-not-found": "cancel", "conflict": "cancel",
              "bad-request": "modify", "not-acceptable": "modify",
              "resource-constraint": "wait"}

MAX_SESSIONS_PER_JID = 10          # SPEC 10.3
IDLE_TIMEOUT = 30 * 60             # SPEC 7.6
FLOOD_EVENTS, FLOOD_WINDOW = 20, 1.0   # more than 20 events per second -> resource-constraint


@dataclass
class Session:
    id: str
    owner: JID                     # full JID that opened it
    node: str
    rev: int = 1
    struct: int = 1
    sent: UI | None = None         # the UI as the client last saw it
    last_used: float = field(default_factory=time.monotonic)
    events: deque = field(default_factory=lambda: deque(maxlen=FLOOD_EVENTS + 1))


def _parse_submit(x: ET.Element | None) -> list[tuple[str, list[str]]]:
    if x is None:
        return []
    out = []
    for f in x.findall(q("field", XDATA)):
        out.append((f.get("var", ""), [v.text or "" for v in f.findall(q("value", XDATA))]))
    return out


class Provider(ClientXMPP):
    NODES: dict[str, str] = {}
    COMMANDS: dict[str, tuple[str, str, str]] = {}   # cmd node -> (name, ui node, action)

    def __init__(self, jid: str, password: str, allow: set[str] | None = None):
        super().__init__(jid, password)
        self.allow = allow if allow is not None else config.allow_list()
        self.sessions: dict[str, Session] = {}
        for p in ("xep_0030", "xep_0004", "xep_0050", "xep_0199", "xep_0231",
                  "xep_0092", "xep_0115", "xep_0334"):
            self.register_plugin(p)
        self["xep_0092"].software_name = "xmpuhi " + type(self).__name__
        self.roster.auto_authorize = None          # decide per JID (SPEC 10.1)
        self.roster.auto_subscribe = False
        ns = self.default_ns
        for el, cb in (("get-ui", self._on_get_ui), ("event", self._on_event),
                       ("close", self._on_close)):
            self.register_handler(CoroutineCallback(
                "rui " + el, MatchXPath("{%s}iq/{%s}%s" % (ns, NS, el)), cb))
        self.add_event_handler("session_start", self._on_start)
        self.add_event_handler("presence_available", self._on_available)
        self.add_event_handler("presence_unavailable", self._on_unavailable)
        self.add_event_handler("presence_subscribe", self._on_subscribe)

    # ------------------------------------------------------------ bot hooks --
    def build_ui(self, node: str, owner: JID | None) -> UI:
        raise NotImplementedError

    async def apply(self, node: str, values: dict[str, list[str]], action: str | None,
                    sender: JID) -> list[tuple[str, str]]:
        raise NotImplementedError

    # ----------------------------------------------------------- start-up ---
    async def _on_start(self, _):
        disco = self["xep_0030"]
        for feat in (NS, "http://jabber.org/protocol/commands", XDATA, "urn:xmpp:bob",
                     "urn:xmpp:ping"):
            disco.add_feature(feat)
        disco.add_identity("automation", "remote-ui", name=type(self).__name__)
        for node, name in self.NODES.items():
            disco.add_item(jid=self.boundjid.full, name=name, node=NS, subnode=node)
            self["xep_0050"].add_command(node=node, name=name, handler=self._cmd_start(node, None))
        for cnode, (name, node, action) in self.COMMANDS.items():
            self["xep_0050"].add_command(node=cnode, name=name,
                                         handler=self._cmd_start(node, action))
        self.send_presence()
        await self.get_roster()
        asyncio.get_running_loop().create_task(self._sweep())
        print("READY", self.boundjid.full, flush=True)

    async def _sweep(self):
        while True:
            await asyncio.sleep(60)
            now = time.monotonic()
            for s in list(self.sessions.values()):
                if now - s.last_used > IDLE_TIMEOUT:
                    self._end(s, "timeout")

    # ---------------------------------------------------- authorization -----
    def authorized(self, jid: JID) -> bool:
        """SPEC 10.1: mutual subscription or allow-list."""
        bare = JID(jid).bare.lower()
        if bare in self.allow:
            return True
        item = self.client_roster[bare] if bare in self.client_roster else None
        return bool(item) and item["subscription"] == "both"

    def _on_subscribe(self, pres):
        who = pres["from"].bare
        if JID(who).bare.lower() in self.allow:
            self.send_presence(pto=who, ptype="subscribed")
            self.send_presence(pto=who, ptype="subscribe")
        else:
            self.send_presence(pto=who, ptype="unsubscribed")

    def _on_available(self, pres):
        # answer a directed presence so the client learns our full JID + caps
        frm = pres["from"]
        if frm.bare == self.boundjid.bare or not self.authorized(frm):
            return
        sub = self.client_roster[frm.bare]["subscription"] if frm.bare in self.client_roster else "none"
        if sub not in ("both", "from"):
            self.send_presence(pto=frm.full)

    def _on_unavailable(self, pres):
        for s in list(self.sessions.values()):
            if s.owner == pres["from"]:
                self.sessions.pop(s.id, None)      # SPEC 7.6: client went offline

    # ------------------------------------------------------------ replies ---
    def _error(self, iq, inv: Invalid):
        r = iq.reply(clear=True)
        r["type"] = "error"
        err = ET.SubElement(r.xml, "{%s}error" % self.default_ns,
                            {"type": ERROR_TYPE.get(inv.condition, "cancel")})
        ET.SubElement(err, "{%s}%s" % (STANZAS, inv.condition))
        if inv.app:
            ET.SubElement(err, q(inv.app), inv.attrs)
        r.send()

    def _push(self, s: Session, payload: ET.Element):
        m = self.make_message(mto=s.owner, mtype="headline")
        m.xml.append(payload)
        ET.SubElement(m.xml, "{%s}no-store" % HINTS)
        m.send()

    def _end(self, s: Session, reason: str):
        if self.sessions.pop(s.id, None):
            self._push(s, ET.Element(q("closed"), {"session": s.id, "reason": reason}))

    # ------------------------------------------------------------ get-ui ----
    async def _on_get_ui(self, iq):
        try:
            if iq["type"] != "get":
                raise Invalid("bad-request")
            if not self.authorized(iq["from"]):
                raise Invalid("forbidden", etype="auth")
            node = iq.xml.find(q("get-ui")).get("node") or next(iter(self.NODES), "")
            if node not in self.NODES:
                raise Invalid("item-not-found")
            owner = iq["from"]
            for s in list(self.sessions.values()):
                if s.owner == owner and s.node == node:
                    self.sessions.pop(s.id)        # SPEC 7.1: replace the old one
            mine = [s for s in self.sessions.values() if s.owner.bare == owner.bare]
            if len(mine) >= MAX_SESSIONS_PER_JID:
                raise Invalid("resource-constraint")
            s = Session(secrets.token_hex(8), owner, node)
            s.sent = self.build_ui(node, owner)
            self.sessions[s.id] = s
        except Invalid as inv:
            return self._error(iq, inv)
        r = iq.reply(clear=True)
        r.xml.append(s.sent.to_xml(node, s.id, s.rev, s.struct))
        r.send()

    # ------------------------------------------------------------- event ----
    async def _on_event(self, iq):
        ev = iq.xml.find(q("event"))
        try:
            # SPEC 10.2, in this order
            if iq["type"] != "set":
                raise Invalid("bad-request")
            if not self.authorized(iq["from"]):
                raise Invalid("forbidden", etype="auth")
            s = self.sessions.get(ev.get("session", ""))
            if s is None:
                raise Invalid("item-not-found", "unknown-session", etype="cancel")
            if s.owner != iq["from"]:
                raise Invalid("forbidden", "not-session-owner", etype="auth")
            now = time.monotonic()
            s.events.append(now)
            if len(s.events) > FLOOD_EVENTS and now - s.events[0] < FLOOD_WINDOW:
                raise Invalid("resource-constraint", etype="wait")
            try:
                rev = int(ev.get("rev", ""))
            except ValueError:
                raise Invalid("bad-request") from None
            if rev < s.struct:
                raise Invalid("conflict", "stale-ui", etype="cancel")
            source, name = ev.get("source", ""), ev.get("name", "")
            check_source(s.sent, source, name)
            values = check_values(s.sent, _parse_submit(ev.find(q("x", XDATA))))
        except Invalid as inv:
            return self._error(iq, inv)
        s.last_used = time.monotonic()
        notes = await self.apply(s.node, values, name, iq["from"])
        r = iq.reply(clear=True)
        payload = self._refresh(s, notes)
        if payload is not None and payload.tag == q("patch"):
            r.xml.append(payload)
            r.send()
        else:
            r.send()
            if payload is not None:               # structural change -> push the full UI
                self._push(s, payload)
        self._refresh_others(s)

    async def _on_close(self, iq):
        el = iq.xml.find(q("close"))
        s = self.sessions.get(el.get("session", ""))
        try:
            if iq["type"] != "set":
                raise Invalid("bad-request")
            if s is None:
                raise Invalid("item-not-found", "unknown-session", etype="cancel")
            if s.owner != iq["from"]:
                raise Invalid("forbidden", "not-session-owner", etype="auth")
        except Invalid as inv:
            return self._error(iq, inv)
        self.sessions.pop(s.id, None)
        iq.reply(clear=True).send()

    # ---------------------------------------------------------- updates -----
    def _refresh(self, s: Session, notes=()) -> ET.Element | None:
        """Re-render one session. Returns a <patch> or <ui> (rev already
        advanced), or None if nothing changed."""
        new = self.build_ui(s.node, s.owner)
        ops = s.sent.diff(new)
        if ops is None:
            s.rev += 1
            s.struct = s.rev
            s.sent = new
            return new.to_xml(s.node, s.id, s.rev, s.struct)
        if not ops and not notes:
            return None
        s.rev += 1
        s.sent = new
        return patch_xml(s.id, s.rev, ops, notes)

    def _refresh_others(self, skip: Session | None = None, notes=()):
        for s in list(self.sessions.values()):
            if s is not skip:
                payload = self._refresh(s, notes)
                if payload is not None:
                    self._push(s, payload)

    def push_all(self, notes=()):
        """Call after the bot's state changed on its own (timer, sensor)."""
        self._refresh_others(None, notes)

    # ------------------------------------------------ Level 1 (XEP-0050) ----
    def _cmd_start(self, node: str, action: str | None):
        def start(iq, session):
            if not self.authorized(iq["from"]):
                raise XMPPError("forbidden", etype="auth")
            if action is not None:                 # one-shot action, e.g. "Raise temperature"
                session["next"] = None
                session["has_next"] = False
                session["payload"] = None
                self.loop.create_task(self._level1_apply(node, {}, action, iq["from"]))
                session["notes"] = [("info", self.COMMANDS_DONE.get(action, "Done"))]
                return session
            ui = self.build_ui(node, iq["from"])
            x = ET.Element(q("x", XDATA), {"type": "form"})
            ET.SubElement(x, q("title", XDATA)).text = ui.title
            for f in ui.fields:
                x.append(f.to_xml())
            session["payload"] = Form(xml=x)
            session["next"] = complete
            session["has_next"] = False
            session["ui_snapshot"] = ui
            return session

        async def complete(payload, session):
            if isinstance(payload, list):
                payload = payload[0] if payload else None
            ui = session["ui_snapshot"]
            submitted = _parse_submit(payload.xml if payload is not None else None)
            try:
                values = check_values(ui, submitted)
            except Invalid as inv:
                raise XMPPError("not-acceptable", text=f"{inv.attrs.get('var', '')}: "
                                f"{inv.attrs.get('reason', inv.condition)}") from None
            notes = await self._level1_apply(node, values, None, session["from"])
            session["payload"] = None
            session["next"] = None
            session["notes"] = notes or [("info", "Saved")]
            return session

        return start

    COMMANDS_DONE: dict[str, str] = {}

    async def _level1_apply(self, node, values, action, sender):
        notes = await self.apply(node, values, action, sender)
        self.push_all(notes)
        return notes


def run(make_bot) -> None:
    """make_bot() -> Provider; called inside the event loop (slixmpp binds to it)."""
    logging.basicConfig(level=logging.INFO if "-v" in sys.argv else logging.WARNING,
                        format="%(asctime)s %(name)s %(levelname)s %(message)s")

    async def main():
        bot = make_bot()
        bot.connect()
        await bot.disconnected

    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
