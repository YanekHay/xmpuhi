"""Put the bots (and bob, if set up) in alice's roster with a mutual subscription (and alice in theirs).

The client only talks to roster contacts (SPEC 9.2); mallory stays out.
scripts/setup.sh runs it at the end. Safe to run again, with the venv active:

    python scripts/seed_roster.py
"""
from __future__ import annotations

import asyncio
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))   # the repo, for `bots`

try:
    from slixmpp import ClientXMPP
except ImportError:
    raise SystemExit("slixmpp is missing: run  source ~/.venvs/xmpuhi/bin/activate  "
                     "(or bash scripts/setup.sh)")

from bots.common import config

USER = "alice"
BOTS = ["thermo", "poll", "evil"]
# bob: a second person, to view the UIs alice designs (optional account)
config.load_env()
if os.environ.get("XMPUHI_BOB_PASSWORD"):
    BOTS.append("bob")


async def login(name: str) -> ClientXMPP:
    jid, pw = config.account(name)
    c = ClientXMPP(jid + "/seed", pw)
    c.roster.auto_authorize = True       # accept the other side's subscribe
    c.roster.auto_subscribe = True       # ...and subscribe back
    c.connect()
    await c.wait_until("session_start", timeout=15)
    await c.get_roster()
    c.send_presence()
    return c


async def main():
    user = await login(USER)
    bots = [await login(b) for b in BOTS]
    for b in bots:
        bare = b.boundjid.bare
        user.update_roster(bare, name=bare.split("@")[0], subscription="none")
        user.send_presence(pto=bare, ptype="subscribe")
    await asyncio.sleep(4)
    await user.get_roster()
    for b in bots:
        bare = b.boundjid.bare
        print(f"{USER} <-> {bare}: {user.client_roster[bare]['subscription']}")
    for c in [user, *bots]:
        c.disconnect()
    await asyncio.sleep(1)


if __name__ == "__main__":
    asyncio.run(main())
