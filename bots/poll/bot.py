"""Poll provider: structural updates (SPEC 7.3/7.4), radio and progress.

Each viewer first sees the question (radio + settings). Voting replaces the
whole UI with the results (a new <ui>, struct = rev). "Next question"
changes the question for everybody, so every open session gets a
structural push. Live vote counts reach the results view as value pushes.
"""
from __future__ import annotations

from slixmpp import JID

from bots.common.provider import Provider
from bots.common.ui import UI, Field, w

QUESTIONS = [
    ("Which protocol carries our remote UIs?",
     [("XMPP", "xmpp"), ("HTTP", "http"), ("Carrier pigeons", "pigeon")]),
    ("Best place for a thermostat?",
     [("Hallway", "hall"), ("Living room", "living"), ("Next to the oven", "oven")]),
    ("Pascal or Python?",
     [("Pascal", "pas"), ("Python", "py"), ("Both, obviously", "both")]),
]


class Poll(Provider):
    NODES = {"poll": "Poll"}
    COMMANDS = {"vote": ("Vote", "poll", "vote")}
    COMMANDS_DONE = {"vote": "Vote counted"}

    def __init__(self, jid: str, password: str, **kw):
        super().__init__(jid, password, **kw)
        self.qi = 0
        self.votes: dict[str, str] = {}          # bare JID -> option value
        self.prefs: dict[str, dict] = {}         # bare JID -> choice/comment/anon/confidence
        self.voted: set[str] = set()

    def _prefs(self, owner) -> dict:
        bare = JID(owner).bare if owner else ""
        return self.prefs.setdefault(bare, {"choice": QUESTIONS[self.qi][1][0][1],
                                            "comment": "", "anon": False,
                                            "confidence": 3})

    # ------------------------------------------------------------- view ----
    def build_ui(self, node: str, owner=None) -> UI:
        q, options = QUESTIONS[self.qi]
        p = self._prefs(owner)
        fields = [
            Field("choice", "list-single", "Your answer", [p["choice"]], options=options),
            Field("comment", "text-single", "Comment", [p["comment"]]),
            Field("anon", "boolean", "Vote anonymously", ["1" if p["anon"] else "0"]),
            Field("confidence", "text-single", "How sure are you? (1-5)",
                  [str(p["confidence"])], datatype="xs:integer", min="1", max="5"),
            Field("qid", "hidden", values=[str(self.qi)]),
            Field("info", "fixed", values=[f"Question {self.qi + 1} of {len(QUESTIONS)}"]),
        ]
        bare = JID(owner).bare if owner else ""
        if bare in self.voted:
            # results view: only what it shows (unplaced fields would be drawn, SPEC 5)
            return UI("Poll", fields[4:], self._results(q, options))
        picked = dict((v, lab) for lab, v in options).get(p["choice"], "")
        layout = w("window",
                   w("vbox",
                     w("label", id="q", text=q, style="heading", wrap=True),
                     w("radio", var="choice", event="pick"),
                     w("group",
                       w("slider", var="confidence", step=1),
                       w("edit", var="comment", maxlength=100, placeholder="optional"),
                       w("checkbox", var="anon"),
                       label="Details"),
                     w("hbox",
                       w("button", id="vote", text="Vote", event="vote", style="primary"),
                       w("button", id="next", text="Next question", event="next",
                         confirm="Move everybody to the next question?"),
                       orient="auto"),
                     w("label", id="status", text=f"Selected: {picked}", style="small")),
                   title="Poll")
        return UI("Poll", fields, layout)

    def _results(self, q, options):
        total = max(1, len(self.votes))
        rows = []
        for i, (lab, val) in enumerate(options):
            n = sum(1 for v in self.votes.values() if v == val)
            rows.append(w("label", id=f"r{i}", text=f"{lab}: {n} vote(s)"))
            rows.append(w("progress", id=f"p{i}", value=int(100 * n / total)))
        return w("window",
                 w("vbox",
                   w("label", id="q", text=q, style="heading", wrap=True),
                   w("group", *rows, label="Results"),
                   w("label", id="total", text=f"{len(self.votes)} vote(s) so far",
                     style="small"),
                   w("hbox",
                     w("button", id="again", text="Change my vote", event="again"),
                     w("button", id="next", text="Next question", event="next",
                       confirm="Move everybody to the next question?"),
                     orient="auto")),
                 title="Poll")

    # ------------------------------------------------------------ logic ----
    async def apply(self, node, values, action, sender: JID):
        notes = []
        p = self._prefs(sender)
        bare = sender.bare
        if "choice" in values:
            p["choice"] = values["choice"][0]
        if "comment" in values:
            p["comment"] = values["comment"][0]
        if "anon" in values:
            p["anon"] = values["anon"][0] == "1"
        if "confidence" in values:
            p["confidence"] = int(values["confidence"][0])
        if action == "vote":
            self.votes[bare] = p["choice"]
            self.voted.add(bare)
            notes.append(("info", "Vote counted"))
        elif action == "again":
            self.voted.discard(bare)
        elif action == "next":
            self.qi = (self.qi + 1) % len(QUESTIONS)
            self.votes.clear()
            self.voted.clear()
            first = QUESTIONS[self.qi][1][0][1]
            for prefs in self.prefs.values():
                prefs["choice"] = first
            notes.append(("info", "New question"))
        return notes
