"""Validation of submitted values (SPEC 10.2 step 5) and event sources (step 4).

Everything is checked before anything is applied (SPEC 8, atomicity).
"""
from __future__ import annotations

import re
from decimal import Decimal, InvalidOperation

from .ui import UI

MAX_VALUE_LEN = 64 * 1024
BOOLEANS = {"0": False, "1": True, "false": False, "true": True}


class Invalid(Exception):
    """A rejected event or command. `app` is our application condition."""

    def __init__(self, condition: str, app: str | None = None, etype: str = "modify",
                 **attrs: str):
        super().__init__(f"{condition}/{app} {attrs}")
        self.condition = condition
        self.app = app
        self.etype = etype
        self.attrs = attrs


def invalid_value(var: str, reason: str) -> Invalid:
    return Invalid("not-acceptable", "invalid-value", var=var, reason=reason)


def check_source(ui: UI, source: str, name: str) -> None:
    """SPEC 10.2 step 4: the widget exists and `name` is its event."""
    wid = ui.widgets().get(source)
    if wid is None:
        raise Invalid("bad-request", "unknown-widget")
    if not name or wid.attrs.get("event") != name:
        raise Invalid("bad-request", "bad-event")


def _check_datatype(var: str, datatype: str | None, lo: str | None, hi: str | None,
                    v: str) -> None:
    if datatype in ("xs:integer", "xs:int", "xs:long", "xs:short", "xs:byte"):
        if not re.fullmatch(r"[+-]?\d{1,18}", v.strip()):
            raise invalid_value(var, "datatype")
        num = Decimal(int(v))
    elif datatype in ("xs:decimal", "xs:double", "xs:float"):
        try:
            num = Decimal(v.strip())
        except InvalidOperation:
            raise invalid_value(var, "datatype") from None
        if not num.is_finite():
            raise invalid_value(var, "datatype")
    elif datatype == "xs:date":
        if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", v):
            raise invalid_value(var, "datatype")
        return
    elif datatype == "xs:time":
        if not re.fullmatch(r"\d{2}:\d{2}(:\d{2})?", v):
            raise invalid_value(var, "datatype")
        return
    else:
        return
    if lo is not None and num < Decimal(lo):
        raise invalid_value(var, "out-of-range")
    if hi is not None and num > Decimal(hi):
        raise invalid_value(var, "out-of-range")


def check_values(ui: UI, submitted: list[tuple[str, list[str]]]) -> dict[str, list[str]]:
    """SPEC 10.2 step 5. `submitted` keeps the order and duplicates of the form.
    Returns {var: values} for the fields the provider may apply."""
    seen: set[str] = set()
    out: dict[str, list[str]] = {}
    for var, values in submitted:
        if var in seen:
            raise invalid_value(var, "duplicate")
        seen.add(var)
        f = ui.field(var)
        if f is None:
            raise invalid_value(var, "unknown-field")
        if f.type == "fixed" or f.readonly:
            raise invalid_value(var, "read-only")
        if f.type == "hidden":
            if values != f.values:
                raise invalid_value(var, "read-only")
            continue
        for v in values:
            if len(v) > MAX_VALUE_LEN:
                raise invalid_value(var, "too-long")
        multi = f.type in ("list-multi", "jid-multi", "text-multi")
        if not multi and len(values) > 1:
            raise invalid_value(var, "datatype")
        maxlen = ui.maxlength(var)
        if maxlen is not None and any(len(v) > maxlen for v in values):
            raise invalid_value(var, "too-long")
        if f.type == "boolean":
            if len(values) != 1 or values[0].strip().lower() not in BOOLEANS:
                raise invalid_value(var, "not-boolean")
            values = ["1" if BOOLEANS[values[0].strip().lower()] else "0"]
        elif f.type in ("list-single", "list-multi"):
            allowed = {val for _, val in f.options}
            if not f.open and any(v not in allowed for v in values):
                raise invalid_value(var, "not-an-option")
        elif f.type == "jid-single" or f.type == "jid-multi":
            if any(not re.fullmatch(r"[^@/\s]+@[^@/\s]+(/\S+)?", v) for v in values):
                raise invalid_value(var, "datatype")
        for v in values:
            _check_datatype(var, f.datatype, f.min, f.max, v)
        out[var] = values
    return out
