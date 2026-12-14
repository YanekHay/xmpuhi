"""Provider conformance tests P-01 .. P-19 (SPEC 11), run against each bot.

Needs the local Prosody (SETUP.md) and the accounts in .env.
Run: python -m pytest tests/provider -v
"""
from __future__ import annotations

import asyncio
import xml.etree.ElementTree as ET

import pytest

from bots.common.ui import NS, XDATA, q

from .conftest import error_of, open_ui

pytestmark = pytest.mark.asyncio(loop_scope="session")

# What each bot offers for the generic checks.
PROFILE = {
    "thermostat": dict(
        ok=("up", "temp_up"),               # a button event that changes something
        ok_patch_id="temp",                  # ...and the widget its patch must touch
        readonly="model",
        text=("note", 200),
        listf=("room", "garage"),
        boolf="eco",
        rangef=("target", "31", "25"),       # var, out-of-range value, valid value
        apply=("target", "target"),          # an event that only applies the values
        command="thermostat",
    ),
    "poll": dict(
        ok=("choice", "pick"),
        ok_values={"choice": "http"},        # pick a different answer -> status changes
        ok_patch_id="status",
        readonly="info",
        text=("comment", 100),
        listf=("choice", "maybe"),
        boolf="anon",
        rangef=("confidence", "9", "4"),
        apply=("choice", "pick"),
        command="poll",
    ),
}


@pytest.fixture
def prof(bot):
    return PROFILE[bot["node"]]


def assert_error(t, el, cond, app=None, **attrs):
    assert t == "error", f"expected error {cond}/{app}, got {t}: {el}"
    c, a, at = error_of(el)
    assert c == cond, (c, a, at)
    assert a == app, (c, a, at)
    for k, v in attrs.items():
        assert at.get(k) == v, at


async def test_p01_normal_event(alice, bot, prof):
    r = await open_ui(alice, bot["jid"], bot["node"])
    src, name = prof["ok"]
    t, el = await r.event(src, name, fields=r.with_values(**prof.get("ok_values", {})))
    assert t == "result"
    assert el is not None and el.tag == q("patch"), "reply must carry a patch"
    # rev = previous + 1; a value push may have arrived in between, so >= 2
    assert el.get("session") == r.session and int(el.get("rev")) >= 2
    ids = [s.get("id") for s in el.findall(q("set"))]
    assert prof["ok_patch_id"] in ids


async def test_p02_unknown_session(alice, bot, prof):
    r = await open_ui(alice, bot["jid"], bot["node"])
    t, el = await r.event(*prof["ok"], session="deadbeef00000000")
    assert_error(t, el, "item-not-found", "unknown-session")


async def test_p03_stale_ui(alice, bot, prof):
    r = await open_ui(alice, bot["jid"], bot["node"])
    t, el = await r.event(*prof["ok"], rev=r.struct - 1)
    assert_error(t, el, "conflict", "stale-ui")


async def test_p04_old_rev_after_value_push_accepted(alice, bot, prof):
    r = await open_ui(alice, bot["jid"], bot["node"])
    var, _, good = prof["rangef"]
    other = good if r.values()[var] != [good] else str(int(good) - 1)
    t, _ = await r.event(*prof["ok"], fields=r.with_values(**{var: other}))
    assert t == "result" and r.rev > r.struct   # a value change moved rev past struct
    t, el = await r.event(*prof["ok"], rev=r.struct)
    assert t == "result", error_of(el)


async def test_p05_unknown_widget(alice, bot, prof):
    r = await open_ui(alice, bot["jid"], bot["node"])
    t, el = await r.event("format_disk", "format_disk")
    assert_error(t, el, "bad-request", "unknown-widget")


async def test_p06_bad_event_name(alice, bot, prof):
    r = await open_ui(alice, bot["jid"], bot["node"])
    t, el = await r.event(prof["ok"][0], "something_else")
    assert_error(t, el, "bad-request", "bad-event")


async def test_p07_read_only(alice, bot, prof):
    r = await open_ui(alice, bot["jid"], bot["node"])
    t, el = await r.event(*prof["ok"], extra=[(prof["readonly"], ["hacked"])])
    assert_error(t, el, "not-acceptable", "invalid-value", var=prof["readonly"],
                 reason="read-only")


async def test_p08_too_long(alice, bot, prof):
    var, maxlen = prof["text"]
    r = await open_ui(alice, bot["jid"], bot["node"])
    t, el = await r.event(*prof["ok"], fields=r.with_values(**{var: "x" * (maxlen + 1)}))
    assert_error(t, el, "not-acceptable", "invalid-value", var=var, reason="too-long")


async def test_p09_not_an_option(alice, bot, prof):
    var, bad = prof["listf"]
    r = await open_ui(alice, bot["jid"], bot["node"])
    t, el = await r.event(*prof["ok"], fields=r.with_values(**{var: bad}))
    assert_error(t, el, "not-acceptable", "invalid-value", var=var, reason="not-an-option")


async def test_p10_not_boolean(alice, bot, prof):
    r = await open_ui(alice, bot["jid"], bot["node"])
    t, el = await r.event(*prof["ok"], fields=r.with_values(**{prof["boolf"]: "maybe"}))
    assert_error(t, el, "not-acceptable", "invalid-value", var=prof["boolf"],
                 reason="not-boolean")


async def test_p11_out_of_range(alice, bot, prof):
    var, bad, _ = prof["rangef"]
    r = await open_ui(alice, bot["jid"], bot["node"])
    t, el = await r.event(*prof["ok"], fields=r.with_values(**{var: bad}))
    assert_error(t, el, "not-acceptable", "invalid-value", var=var, reason="out-of-range")


async def test_p12_duplicate(alice, bot, prof):
    var, _, good = prof["rangef"]
    r = await open_ui(alice, bot["jid"], bot["node"])
    t, el = await r.event(*prof["ok"], extra=[(var, [good])])
    assert_error(t, el, "not-acceptable", "invalid-value", var=var, reason="duplicate")


async def test_p13_event_as_get(alice, bot, prof):
    r = await open_ui(alice, bot["jid"], bot["node"])
    t, el = await r.event(*prof["ok"], typ="get")
    assert_error(t, el, "bad-request")


async def test_p14_not_session_owner(alice, alice2, bot, prof):
    r = await open_ui(alice, bot["jid"], bot["node"])
    r.c = alice2                              # same bare JID, other resource
    t, el = await r.event(*prof["ok"])
    assert_error(t, el, "forbidden", "not-session-owner")


async def test_p15_forbidden(mallory, bot, prof):
    t, el = await mallory.iq(bot["jid"], "get", f'<get-ui xmlns="{NS}" node="{bot["node"]}"/>')
    assert_error(t, el, "forbidden")
    t, el = await mallory.iq(
        bot["jid"], "set",
        f'<command xmlns="http://jabber.org/protocol/commands" node="{prof["command"]}" '
        f'action="execute"/>')
    assert t == "error" and error_of(el)[0] == "forbidden", (t, el)


async def test_p16_atomic(alice, bot, prof):
    var, _, good = prof["rangef"]
    lvar, bad = prof["listf"]
    r = await open_ui(alice, bot["jid"], bot["node"])
    before = r.values()
    new_val = good if before[var] != [good] else str(int(good) - 1)
    t, el = await r.event(*prof["ok"], fields=r.with_values(**{var: new_val, lvar: bad}))
    assert_error(t, el, "not-acceptable", "invalid-value", var=lvar)
    r2 = await open_ui(alice, bot["jid"], bot["node"])
    assert r2.values()[var] == before[var], "nothing may change after a rejected event"


async def test_p17_offline_ends_session(alice, new_client, bot, prof):
    other = await new_client("alice", "p17")
    r = await open_ui(other, bot["jid"], bot["node"])
    other.disconnect()
    await asyncio.sleep(1.5)                 # server sends unavailable to the bot
    r.c = alice
    t, el = await r.event(*prof["ok"])
    assert_error(t, el, "item-not-found", "unknown-session")


async def test_p18_flood(alice, bot, prof):
    r = await open_ui(alice, bot["jid"], bot["node"])
    results = await asyncio.gather(*[
        alice.iq(bot["jid"], "set", r.event_xml(prof["ok"][0], prof["ok"][1], rev=r.struct))
        for _ in range(40)])
    conds = [error_of(el)[0] for t, el in results if t == "error"]
    assert "resource-constraint" in conds, conds


async def test_p19_level1_matches_level2(alice, bot, prof):
    var, _, good = prof["rangef"]
    r = await open_ui(alice, bot["jid"], bot["node"])
    target = good if r.values()[var] != [good] else str(int(good) - 1)
    cmd = "http://jabber.org/protocol/commands"
    t, el = await alice.iq(bot["jid"], "set",
                           f'<command xmlns="{cmd}" node="{prof["command"]}" action="execute"/>')
    assert t == "result", error_of(el)
    sid = el.get("sessionid")
    form = el.find(q("x", XDATA))
    assert form is not None and form.get("type") == "form"
    vars_in_form = {f.get("var") for f in form.findall(q("field", XDATA))}
    assert set(r.values()) <= vars_in_form, "Level 1 must offer the same fields"
    sub = ET.Element("{%s}command" % cmd, {"node": prof["command"], "sessionid": sid,
                                           "action": "complete"})
    x = ET.SubElement(sub, q("x", XDATA), {"type": "submit"})
    for v, vals in r.with_values(**{var: target}):
        f = ET.SubElement(x, q("field", XDATA), {"var": v})
        for val in vals:
            ET.SubElement(f, q("value", XDATA)).text = val
    t, el = await alice.iq(bot["jid"], "set", sub)
    assert t == "result", error_of(el)
    assert el.get("status") == "completed"
    r2 = await open_ui(alice, bot["jid"], bot["node"])
    assert r2.values()[var] == [target]
    # the same value through Level 2 gives the same state
    t, _ = await r2.event(*prof["apply"], fields=r2.with_values(**{var: target}))
    assert t == "result"
    r3 = await open_ui(alice, bot["jid"], bot["node"])
    assert r3.values()[var] == [target]
