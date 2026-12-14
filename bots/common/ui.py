"""The <ui> document (SPEC section 5): data model, layout tree, XML, diffs.

A provider builds a fresh `UI` from its state whenever something changes.
`diff()` compares it with the UI the client last saw and returns either the
value-only patch operations (SPEC 7.3) or None when the structure changed
and a full <ui> has to be sent instead.
"""
from __future__ import annotations

import xml.etree.ElementTree as ET
from dataclasses import dataclass, field as dc_field

NS = "urn:xmpuhi:remote-ui:0"
XDATA = "jabber:x:data"
XVAL = "http://jabber.org/protocol/xdata-validate"


def q(tag: str, ns: str = NS) -> str:
    return "{%s}%s" % (ns, tag)


# Widget attributes a patch may change (SPEC 7.3). Everything else is structure.
PATCHABLE = {"text", "title", "label", "visible", "enabled", "hint", "style",
             "value", "min", "max", "src", "alt"}

INPUT_WIDGETS = {"edit", "password", "textarea", "spin", "slider", "date", "time",
                 "datetime", "checkbox", "switch", "dropdown", "combo", "radio",
                 "listbox", "checklist", "jid", "jidlist", "file"}


@dataclass
class Field:
    """One XEP-0004 field. `readonly` is provider-side only: never accepted back."""
    var: str
    type: str = "text-single"
    label: str = ""
    values: list[str] = dc_field(default_factory=list)
    options: list[tuple[str, str]] = dc_field(default_factory=list)  # (label, value)
    datatype: str | None = None        # XEP-0122, e.g. "xs:integer"
    min: str | None = None
    max: str | None = None
    open: bool = False                 # list-single + <open/>: free text allowed
    readonly: bool = False

    def to_xml(self) -> ET.Element:
        f = ET.Element(q("field", XDATA), {"var": self.var, "type": self.type})
        if self.label:
            f.set("label", self.label)
        if self.datatype or self.open:
            v = ET.SubElement(f, q("validate", XVAL))
            if self.datatype:
                v.set("datatype", self.datatype)
            if self.open:
                ET.SubElement(v, q("open", XVAL))
            if self.min is not None or self.max is not None:
                r = ET.SubElement(v, q("range", XVAL))
                if self.min is not None:
                    r.set("min", self.min)
                if self.max is not None:
                    r.set("max", self.max)
        for val in self.values:
            ET.SubElement(f, q("value", XDATA)).text = val
        for lab, val in self.options:
            o = ET.SubElement(f, q("option", XDATA), {"label": lab})
            ET.SubElement(o, q("value", XDATA)).text = val
        return f

    def structure(self) -> tuple:
        return (self.var, self.type, self.label, self.datatype, self.min, self.max,
                self.open)


@dataclass
class W:
    """A layout element: container or widget."""
    tag: str
    attrs: dict[str, str] = dc_field(default_factory=dict)
    children: list["W"] = dc_field(default_factory=list)
    extra: list[ET.Element] = dc_field(default_factory=list)  # e.g. table/chart payload

    @property
    def key(self) -> str | None:
        return self.attrs.get("id") or self.attrs.get("var")

    def walk(self):
        yield self
        for c in self.children:
            yield from c.walk()

    def to_xml(self) -> ET.Element:
        e = ET.Element(q(self.tag), dict(self.attrs))
        for c in self.children:
            e.append(c.to_xml())
        for x in self.extra:
            e.append(x)
        return e

    def structure(self) -> tuple:
        fixed = tuple(sorted((k, v) for k, v in self.attrs.items() if k not in PATCHABLE))
        return (self.tag, fixed, tuple(c.structure() for c in self.children),
                tuple(ET.tostring(x) for x in self.extra))


def w(tag: str, *children: W, **attrs) -> W:
    """Build a widget. Python-friendly attrs: booleans become true/false,
    numbers become strings, `id_` maps to `id`."""
    out = {}
    for k, v in attrs.items():
        if v is None:
            continue
        k = k.rstrip("_")
        if isinstance(v, bool):
            v = "true" if v else "false"
        out[k] = str(v)
    return W(tag, out, list(children))


@dataclass
class UI:
    title: str
    fields: list[Field]
    layout: W                      # the <window>

    # --- lookups -------------------------------------------------------------
    def field(self, var: str) -> Field | None:
        for f in self.fields:
            if f.var == var:
                return f
        return None

    def widgets(self) -> dict[str, W]:
        """Widgets by id or var (they share one namespace, SPEC 5)."""
        return {x.key: x for x in self.layout.walk() if x.key}

    def maxlength(self, var: str) -> int | None:
        for x in self.layout.walk():
            if x.attrs.get("var") == var and "maxlength" in x.attrs:
                return int(x.attrs["maxlength"])
        return None

    # --- XML -----------------------------------------------------------------
    def to_xml(self, node: str, session: str, rev: int, struct: int) -> ET.Element:
        ui = ET.Element(q("ui"), {"node": node, "session": session,
                                  "rev": str(rev), "struct": str(struct)})
        x = ET.SubElement(ui, q("x", XDATA), {"type": "form"})
        ET.SubElement(x, q("title", XDATA)).text = self.title
        for f in self.fields:
            x.append(f.to_xml())
        lay = ET.SubElement(ui, q("layout"))
        lay.append(self.layout.to_xml())
        return ui

    # --- diff ----------------------------------------------------------------
    def structure(self) -> tuple:
        return (self.title, tuple(f.structure() for f in self.fields),
                self.layout.structure())

    def diff(self, new: "UI") -> list[ET.Element] | None:
        """Patch operations that turn self into new, or None if the structure
        changed (then a full <ui> must be sent)."""
        if self.structure() != new.structure():
            return None
        ops: list[ET.Element] = []
        old_w = self.widgets()
        for key, nw in new.widgets().items():
            ow = old_w[key]
            changed = {k: v for k, v in nw.attrs.items()
                       if k in PATCHABLE and ow.attrs.get(k) != v}
            # attributes that disappeared fall back to their defaults
            for k in ow.attrs:
                if k in PATCHABLE and k not in nw.attrs:
                    changed[k] = {"visible": "true", "enabled": "true"}.get(k, "")
            if changed and "id" in nw.attrs:
                ops.append(ET.Element(q("set"), {"id": nw.attrs["id"], **changed}))
        for nf in new.fields:
            of = self.field(nf.var)
            if of.values != nf.values:
                s = ET.Element(q("set"), {"var": nf.var})
                for v in nf.values:
                    ET.SubElement(s, q("value")).text = v
                ops.append(s)
            if of.options != nf.options:
                o = ET.Element(q("options"), {"var": nf.var})
                for lab, val in nf.options:
                    oe = ET.SubElement(o, q("option"), {"label": lab})
                    ET.SubElement(oe, q("value")).text = val
                ops.append(o)
        return ops


def patch_xml(session: str, rev: int, ops: list[ET.Element],
              notes: list[tuple[str, str]] = ()) -> ET.Element:
    p = ET.Element(q("patch"), {"session": session, "rev": str(rev)})
    for op in ops:
        p.append(op)
    for typ, text in notes:
        ET.SubElement(p, q("note"), {"type": typ}).text = text
    return p
