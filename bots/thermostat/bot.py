"""Thermostat provider: core widgets, value pushes, an image via BoB.

The device state is shared: every open session sees the same thermostat, so
a change from one client is pushed to all others. A simulated room
temperature moves toward the target every few seconds (value pushes), and a
"Saved at" status follows each change one second later.
"""
from __future__ import annotations

import asyncio
import time

from slixmpp import JID

from bots.common import png
from bots.common.provider import Provider
from bots.common.ui import UI, Field, w

ROOMS = [("Kitchen", "kitchen"), ("Bedroom", "bed"), ("Living room", "living")]
TICK = 3.0


class Thermostat(Provider):
    NODES = {"thermostat": "Thermostat"}
    COMMANDS = {"temp_up": ("Raise temperature", "thermostat", "temp_up"),
                "temp_down": ("Lower temperature", "thermostat", "temp_down")}
    COMMANDS_DONE = {"temp_up": "Target raised", "temp_down": "Target lowered"}

    def __init__(self, jid: str, password: str, **kw):
        super().__init__(jid, password, **kw)
        self.target = 21
        self.current = 19.0
        self.note = ""
        self.eco = False
        self.room = "kitchen"
        self.status = "Ready"
        self.cam_cid = ""
        self._cids: dict[int, str] = {}
        self.add_event_handler("session_start", self._start_sim)

    # ------------------------------------------------------------- view ----
    def build_ui(self, node: str, owner=None) -> UI:
        heating = max(0, min(100, int((self.target - self.current) * 25)))
        fields = [
            Field("target", "text-single", "Target", [str(self.target)],
                  datatype="xs:integer", min="5", max="30"),
            Field("note", "text-single", "Note", [self.note]),
            Field("eco", "boolean", "Eco mode", ["1" if self.eco else "0"]),
            Field("room", "list-single", "Room", [self.room], options=ROOMS),
            Field("device", "hidden", values=["th-01"]),
            Field("model", "fixed", values=["Model XT-100, firmware 1.4"]),
        ]
        layout = w("window",
                   w("vbox",
                     w("label", id="temp", text=f"Target {self.target} °C", style="heading"),
                     w("label", id="now", text=f"Room {self.current:.1f} °C"),
                     w("progress", id="heat", value=heating, hint="Heating power"),
                     w("hbox",
                       w("button", id="down", text="-", event="temp_down",
                         enabled=self.target > 5),
                       w("button", id="up", text="+", event="temp_up",
                         enabled=self.target < 30),
                       orient="auto"),
                     w("slider", var="target", step=1, event="target", trigger="release"),
                     w("group",
                       w("edit", var="note", maxlength=200, placeholder="type a note..."),
                       w("button", id="save", text="Save note", event="save_note",
                         style="primary"),
                       w("checkbox", var="eco", event="eco"),
                       w("dropdown", var="room", event="room"),
                       label="Settings"),
                     w("image", id="cam", src=self.cam_cid, alt="Room temperature gauge",
                       width=160, height=24),
                     w("label", id="status", text=self.status, style="small")),
                   title="Thermostat")
        return UI("Thermostat", fields, layout)

    # ------------------------------------------------------------ logic ----
    async def apply(self, node, values, action, sender: JID):
        notes = []
        if "target" in values:
            self.target = int(values["target"][0])
        if "note" in values:
            self.note = values["note"][0]
        if "eco" in values:
            self.eco = values["eco"][0] == "1"
        if "room" in values:
            self.room = values["room"][0]
        if action == "temp_up":
            self.target = min(30, self.target + 1)
        elif action == "temp_down":
            self.target = max(5, self.target - 1)
        elif action == "save_note":
            notes.append(("info", "Note saved"))
        if self.eco and self.target > 19:
            self.target = 19
            notes.append(("warn", "Eco mode caps the target at 19 °C"))
        await self._update_cam()
        self.status = "Saving..."
        asyncio.get_running_loop().call_later(1.0, self._saved)
        return notes

    def _saved(self):
        self.status = "Saved at " + time.strftime("%H:%M:%S")
        self.push_all()

    async def _update_cam(self):
        """A gauge: filled up to the room temperature, colour by heat."""
        key = int(self.current * 2)
        if key not in self._cids:
            frac = (self.current - 5) / 25
            fill = int(160 * max(0.0, min(1.0, frac)))
            r, b = int(255 * frac), int(255 * (1 - frac))

            def px(x, y):
                if y in (0, 23) or x in (0, 159):
                    return (60, 60, 60)
                return (r, 80, b) if x < fill else (235, 235, 235)

            self._cids[key] = await self["xep_0231"].set_bob(png.encode(160, 24, px),
                                                              "image/png")
        self.cam_cid = "cid:" + self._cids[key]

    # ------------------------------------------------------- simulation ----
    async def _start_sim(self, _):
        await self._update_cam()
        asyncio.get_running_loop().create_task(self._simulate())

    async def _simulate(self):
        while True:
            await asyncio.sleep(TICK)
            if abs(self.current - self.target) < 0.25:
                continue
            self.current += 0.5 if self.current < self.target else -0.5
            await self._update_cam()
            self.push_all()
