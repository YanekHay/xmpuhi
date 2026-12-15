"""Live view tests D-08..D-12 (SPEC 11): the designer sees what the contact
does in the UI, and can work in it too (client/view/liveform).

Same setup as test_designer: the real client runs as alice and serves a
design; a scripted client plays the contact. --live opens the live view when
the contact opens the UI, --live-set changes one field in it, and the client
logs what the live view shows ("live view: var="value" ...").
"""
from __future__ import annotations

import asyncio
import os
import subprocess
import threading
import time
import xml.etree.ElementTree as ET

import pytest

from bots.common import config
from test_designer import (CLIENT, NS, VIEWER, XDATA, _login, _open, design_xml, event,
                                        error_of, next_push, pytestmark, q, widget)  # noqa: F401

TEXTAREA_FIELD = '<field var="textarea1" label="textarea1" type="text-multi"><value></value></field>'
EXTRA = ('<textarea var="textarea1" text="" maxlength="2000" x="240" y="60" w="200" h="90"/>'
         '<checkbox var="checkbox1" text="Night" event="change" x="240" y="160" w="150" h="24"/>')
CHECK_FIELD = '<field var="checkbox1" label="checkbox1" type="boolean"><value>0</value></field>'


def live_design(button_x=40, extra=""):
    return design_xml(button_x, EXTRA + extra).replace("</x><layout>", TEXTAREA_FIELD + CHECK_FIELD + "</x><layout>")


class Alice:
    def __init__(self, tmp_path, *args):
        self.file = tmp_path / config.account("alice")[0] / f"{config.account(VIEWER)[0]}.xml"
        self.file.parent.mkdir(parents=True)
        self.file.write_text(live_design())
        self.lines: list[str] = []
        self.proc = subprocess.Popen(
            [str(CLIENT), "--account=alice", f"--live={config.account(VIEWER)[0]}", "--quit-after=50", *args],
            cwd=str(CLIENT.parent), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
            env=dict(os.environ, XMPUHI_DESIGN_DIR=str(tmp_path)))
        threading.Thread(target=lambda: [self.lines.append(x) for x in self.proc.stdout], daemon=True).start()

    async def sees(self, text, timeout=8):
        end = time.time() + timeout
        while time.time() < end:
            if any(x.startswith("LOG live view:") and text in x for x in self.lines):
                return
            await asyncio.sleep(0.1)
        pytest.fail(f"live view never showed {text}:\n" + "".join(self.lines[-15:]))

    def last(self):
        return [x for x in self.lines if x.startswith("LOG live view:")][-1]

    def stop(self):
        self.proc.terminate()
        self.proc.wait(timeout=10)


async def _viewer(alice):
    c = await _login(VIEWER, "live")
    for _ in range(200):
        if c.alice and any("serving 1 designed UI" in x for x in alice.lines):
            return c
        await asyncio.sleep(0.1)
    pytest.fail("no presence from alice's client:\n" + "".join(alice.lines))


def full(**over):
    v = {"slider1": "50", "edit1": "", "dropdown1": "Low", "textarea1": "", "checkbox1": "0", **over}
    return list(v.items())


async def _event(v, ui, source, rev=None, **values):
    t, r = await v.iq("set", event(ui, source, "change", full(**values), rev or int(ui.get("rev"))))
    assert t == "result", error_of(r)


async def test_d08_live_view_follows_the_contact(tmp_path):
    alice = Alice(tmp_path)
    try:
        v = await _viewer(alice)
        ui = await _open(v)
        for w in ("edit1", "textarea1", "slider1"):       # reported while typing / dragging
            assert widget(ui.find(q("layout")), w).get("trigger") == "change"
        await _event(v, ui, "checkbox1", checkbox1="1")
        await alice.sees('checkbox1="1"')
        await _event(v, ui, "edit1", checkbox1="1", edit1="hel")
        await alice.sees('edit1="hel"')
        await _event(v, ui, "edit1", checkbox1="1", edit1="")    # cleared, not "unchanged"
        await _event(v, ui, "textarea1", checkbox1="1", textarea1="two <words> & more")
        await alice.sees('textarea1="two <words> & more"')
        assert 'edit1=""' in alice.last()
        await _event(v, ui, "slider1", checkbox1="1", slider1="83")
        await alice.sees('slider1="83"')
        v.disconnect()
    finally:
        alice.stop()


async def test_d09_designer_changes_a_field_live(tmp_path):
    alice = Alice(tmp_path, "--live-set=edit1:from alice & co")
    try:
        v = await _viewer(alice)
        ui = await _open(v)
        p = await next_push(v, 10)
        assert p.tag == q("patch") and p.get("rev") == "2"
        s = p.find(q("set"))
        assert s.get("var") == "edit1" and s.find(q("value")).text == "from alice & co"
        await alice.sees('edit1="from alice & co"')
        # sent before the contact's client saw that patch: accepted, does not undo it
        await _event(v, ui, "slider1", rev=1, slider1="20")
        await alice.sees('slider1="20"')
        assert 'edit1="from alice & co"' in alice.last()
        # after seeing it, the contact's own text counts again
        await _event(v, ui, "edit1", rev=2, slider1="20", edit1="from the contact")
        await alice.sees('edit1="from the contact"')
        v.disconnect()
    finally:
        alice.stop()


async def test_d10_d11_input_survives_edits_and_refetch(tmp_path):
    alice = Alice(tmp_path)
    try:
        v = await _viewer(alice)
        ui = await _open(v)
        await _event(v, ui, "edit1", edit1="keep me", slider1="70")
        alice.file.write_text(live_design(extra='<label id="label2" text="New" x="300" y="16" w="80" h="24"/>'))
        u = await next_push(v)
        assert u.tag == q("ui")

        def value(doc, var):
            return [f.find(q("value", XDATA)).text for f in doc.iter(q("field", XDATA)) if f.get("var") == var][0]
        assert (value(u, "edit1"), value(u, "slider1")) == ("keep me", "70")
        await alice.sees('edit1="keep me"')
        # D-11: a client that re-fetches (stale-ui, gap) gets its input back in the new session
        again = await _open(v)
        assert again.get("session") != ui.get("session") and value(again, "edit1") == "keep me"
        # ...but not after closing
        await v.iq("set", f'<close xmlns="{NS}" session="{again.get("session")}"/>')
        assert value(await _open(v), "edit1") in (None, "")
        v.disconnect()
    finally:
        alice.stop()


async def test_d12_invalid_input_never_reaches_the_live_view(tmp_path):
    alice = Alice(tmp_path)
    try:
        v = await _viewer(alice)
        ui = await _open(v)
        t, err = await v.iq("set", event(ui, "slider1", "change", full(slider1="999", edit1="sneaky"), 1))
        assert t == "error" and error_of(err)[2]["reason"] == "out-of-range"
        await _event(v, ui, "slider1", slider1="10")
        await alice.sees('slider1="10"')
        assert not any("live view" in x and ("999" in x or "sneaky" in x) for x in alice.lines)
        v.disconnect()
    finally:
        alice.stop()
