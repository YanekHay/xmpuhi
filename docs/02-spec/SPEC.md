# Remote UI over XMPP - Protocol Specification

| | |
|---|---|
| Status | Draft 0.1 (2026-11-09) |
| Namespace | `urn:xmpuhi:remote-ui:0` (pending approval; `:0` = experimental, a breaking change bumps it to `:1`) |
| Roles | **Provider**: an XMPP entity (usually a bot) that offers a UI. **Client**: an XMPP client that renders it. |

The key words MUST, MUST NOT, SHOULD, SHOULD NOT and MAY are used as in RFC 2119.

---

## 1. Design principles

1. **Standards first.** Anything an existing XEP already covers is done with that XEP. Our namespace only adds what no XEP provides: a layout tree, per-widget events, incremental patches and server-side pushes.
2. **Data model = XEP-0004 form.** Every input in the UI is a normal XEP-0004 data form field. Our layout only says *where* and *as what* each field is drawn. Because of this, the same UI degrades to a plain ad-hoc command (XEP-0050) for clients that don't know our namespace.
3. **Description, never code.** A UI is a tree of elements from a closed list. There are no scripts and no expressions, and the client never fetches anything without explicit rules.
4. **Neither side trusts the other.** The client validates every UI before building it. The provider validates every event before applying it. See section 10.

---

## 2. Standards used

| Spec | Used for |
|---|---|
| RFC 6120 / 6121 | Core: streams, TLS, SASL, stanzas, roster, presence, stanza errors |
| XEP-0030 Service Discovery | Advertising support; listing a provider's UIs (`disco#items`) |
| XEP-0115 Entity Capabilities | Avoid a disco query per contact; cache features by hash |
| XEP-0004 Data Forms | Field definitions, values, event submissions, tables (`reported`/`item`) |
| XEP-0122 Data Forms Validation | Datatypes (`xs:integer`, `xs:date`, ...), ranges, open lists |
| XEP-0141 Data Forms Layout | Pages/sections in the Level-1 fallback; our `tabs`/`group` map onto it |
| XEP-0221 Data Forms Media Element | Media inside form fields (e.g. CAPTCHA images) |
| XEP-0231 Bits of Binary | Images and media carried over XMPP itself (`cid:` URIs) |
| XEP-0050 Ad-Hoc Commands | Level-1 fallback, usable from any standard client (e.g. Gajim) |
| XEP-0199 XMPP Ping | Liveness |
| XEP-0334 Message Processing Hints | `<no-store/>` on pushes |
| XEP-0092 Software Version | Optional, for debugging |
| XEP-0147 XMPP URI Scheme | `xmpp:` links |
| XEP-0363 HTTP File Upload | `file` widget (optional set, stretch goal) |

**Considered and not used:**
- XEP-0071 XHTML-IM: deprecated, and HTML is the wrong model for safety.
- XEP-0060 PubSub: built for one-to-many broadcast. Our pushes go to one session, so a directed `<message>` is simpler. PubSub is a possible future option for "many viewers of one dashboard".

---

## 3. Two levels of support

| | Level 1 - standard | Level 2 - live UI (this spec) |
|---|---|---|
| Protocol | XEP-0050 + XEP-0004 (+0122, 0141, 0221) | `urn:xmpuhi:remote-ui:0` |
| Works in | Any client with ad-hoc command support | Our client |
| Layout | Linear form, optional pages/sections | Boxes, grids, tabs, groups |
| Interaction | Fill in the form, press Complete | Per-widget events, instant feedback |
| Server pushes | No | Yes |

A provider **MUST** offer each Level-2 UI as a Level-1 command too, using the same fields. Buttons have no Level-1 equivalent. A provider SHOULD expose important button actions as separate commands, e.g. "Raise temperature".

Our client **MUST** support both levels. It uses Level 2 when the provider advertises it, and Level 1 otherwise.

---

## 4. Discovery

### 4.1 Provider features

The provider's `disco#info` MUST include:

```xml
<feature var="urn:xmpuhi:remote-ui:0"/>
<feature var="http://jabber.org/protocol/commands"/>
<feature var="jabber:x:data"/>
<feature var="urn:xmpp:bob"/>
<feature var="urn:xmpp:ping"/>
```

Both sides SHOULD publish XEP-0115 caps in their presence. The client SHOULD skip the `disco#info` query when it already has a cached, verified caps hash.

### 4.2 Listing UIs

A provider can offer several UIs. They are listed as `disco#items` on our node:

```xml
<iq type="get" to="thermo@example.org/bot" id="d2">
  <query xmlns="http://jabber.org/protocol/disco#items" node="urn:xmpuhi:remote-ui:0"/>
</iq>

<iq type="result" from="thermo@example.org/bot" id="d2">
  <query xmlns="http://jabber.org/protocol/disco#items" node="urn:xmpuhi:remote-ui:0">
    <item jid="thermo@example.org/bot" node="thermostat" name="Thermostat"/>
    <item jid="thermo@example.org/bot" node="schedule"   name="Weekly schedule"/>
  </query>
</iq>
```

The same nodes SHOULD appear as XEP-0050 commands with the same names.

### 4.3 Client features and optional widget sets

The client advertises the core feature plus every **optional widget set** it supports:

| Feature | Widgets it enables |
|---|---|
| `urn:xmpuhi:remote-ui:0` | Core set (section 6) |
| `urn:xmpuhi:remote-ui:0#table` | `table` |
| `urn:xmpuhi:remote-ui:0#chart` | `chart` |
| `urn:xmpuhi:remote-ui:0#media` | `audio`, `video` |
| `urn:xmpuhi:remote-ui:0#remote-media` | `https:` sources for `image`/`audio`/`video` |
| `urn:xmpuhi:remote-ui:0#upload` | `file` |
| `urn:xmpuhi:remote-ui:0#canvas` | `canvas` (children placed at fixed positions, section 6.2) |

A provider **MUST NOT** send a widget from an optional set the client didn't advertise. It learns the client's features from caps or a `disco#info` to the client's full JID. A client **MUST** reject a UI that contains an element it doesn't know (section 9.1).

---

## 5. The `<ui>` document

```xml
<ui xmlns="urn:xmpuhi:remote-ui:0" node="thermostat" session="48ff3e00a1b2c3d4" rev="1" struct="1">
  <x xmlns="jabber:x:data" type="form">            <!-- 1. data model (XEP-0004) -->
    <title>Thermostat</title>
    <field var="target" type="text-single" label="Target">
      <validate xmlns="http://jabber.org/protocol/xdata-validate" datatype="xs:integer">
        <range min="5" max="30"/>
      </validate>
      <value>21</value>
    </field>
    <field var="note" type="text-single" label="Note"/>
    <field var="eco"  type="boolean"     label="Eco mode"><value>0</value></field>
    <field var="room" type="list-single" label="Room">
      <value>kitchen</value>
      <option label="Kitchen"><value>kitchen</value></option>
      <option label="Bedroom"><value>bed</value></option>
    </field>
  </x>
  <layout>                                          <!-- 2. view (this spec) -->
    <window title="Thermostat">
      <vbox>
        <label id="temp" text="21 °C" style="heading"/>
        <hbox orient="auto">
          <button id="down" text="-" event="temp_down"/>
          <button id="up"   text="+" event="temp_up"/>
        </hbox>
        <slider var="target" step="1" event="target" trigger="release"/>
        <edit var="note" maxlength="200" placeholder="type a note..."/>
        <checkbox var="eco" event="eco"/>
        <dropdown var="room" event="room"/>
        <image id="cam" src="cid:sha1+8f35fef110ffc5df08d579a50083ff9308fb6242@bob.xmpp.org" alt="Room camera"/>
        <label id="status" text="Ready"/>
      </vbox>
    </window>
  </layout>
</ui>
```

| Attribute | Meaning |
|---|---|
| `node` | Which of the provider's UIs this is (section 4.2) |
| `session` | Chosen by the provider: random, at least 64 bits, hex. Identifies one open UI on one client. |
| `rev` | Incremented by 1 for every `<ui>` or `<patch>` the provider sends in this session |
| `struct` | The `rev` at which the *structure* (layout tree or field definitions) last changed |

Rules:
- There is exactly one `<x type="form">` and exactly one `<layout>` holding exactly one `<window>`.
- Every input widget is bound to a field with `var`. The field's `label` is used as the widget's caption unless the widget sets `text`.
- A field that isn't placed in the layout is drawn after the layout with its default widget (section 6.4). `hidden` fields are never drawn.
- `id` and `var` values share one namespace, must be unique within the UI, and match `[A-Za-z0-9_.-]{1,64}`.

---

## 6. Widgets

### 6.1 Common attributes (all widgets)

| Attribute | Default | Meaning |
|---|---|---|
| `id` | - | Required if the widget is a patch target or sends events and has no `var` |
| `visible` | `true` | Shown or hidden |
| `enabled` | `true` | Greyed out if `false` |
| `hint` | - | Tooltip text |
| `expand` | `false` | Take the free space along the parent box's direction |

### 6.2 Containers

| Element | Attributes | Meaning | XEP-0141 equivalent |
|---|---|---|---|
| `window` | `title` | Root. Exactly one. | form `<title>` |
| `vbox` | `spacing` | Children top to bottom | - |
| `hbox` | `spacing`, `orient` = `horizontal`\|`auto` | Children side by side. `auto` stacks them vertically while the window is taller than wide. | - |
| `grid` | `columns` (1-12) | Children placed row by row | - |
| `group` | `label` | Titled frame | `section` |
| `tabs` / `tab` | `tab`: `label`. `tabs`: optional `event` | Tabbed pages | `page` |
| `scroll` | - | One child, scrolls if too large | - |
| `canvas` | `width`, `height` (1-4096, required) | Fixed-size area. Children are placed at positions, not laid out. Set `#canvas` | - |

**Positions on a `canvas`.** Every direct child of a `canvas` MUST have `x` and `y` (0-4096 px from the canvas's top left) and MAY have `w` and `h` (1-4096 px; without them the widget keeps its natural size). These four attributes are invalid anywhere else. Children may overlap; later ones are drawn on top. A designer that edits a UI live moves or resizes a widget with a patch (section 7.3), so the user's input in other widgets is kept.

### 6.3 Display widgets (not bound to a field)

| Element | Attributes | Events | Set |
|---|---|---|---|
| `label` | `text`, `style` = `normal`\|`heading`\|`small`\|`mono`, `wrap` | - | core |
| `separator` | - | - | core |
| `button` | `text`, `event`, `style` = `normal`\|`primary`\|`danger`, `confirm` (text of a confirmation dialog shown before sending) | click | core |
| `progress` | `value`, `min` (0), `max` (100). No `value` = indeterminate. | - | core |
| `image` | `src`, `alt`, `width`, `height`, `fit` = `contain`\|`cover`\|`none`, `event` | click | core |
| `link` | `text`, `href` (`xmpp:` or `https:` only) | none; opened locally after the user confirms | core |
| `table` | `key` (column var that identifies a row), `event`. Child: one `<x xmlns="jabber:x:data" type="result">` with `<reported>` and `<item>`s | select (value = key of the row) | `#table` |
| `chart` | `kind` = `line`\|`bar`, `title`. Children: `<series name="..."><pt x="" y=""/>...</series>` | - | `#chart` |
| `audio` | `src`, `type` (MIME) | none; the user starts playback | `#media` |
| `video` | `src`, `type`, `width`, `height` | none; the user starts playback | `#media` |

### 6.4 Input widgets (bound to an XEP-0004 field with `var`)

| Element | Field type (XEP-0004) + validation (XEP-0122) | Extra attributes | Default `trigger` |
|---|---|---|---|
| `edit` | `text-single` | `maxlength`, `placeholder`, `trigger` = `none`\|`enter`\|`change` | `none` |
| `password` | `text-private` | `maxlength` | `none` |
| `textarea` | `text-multi` | `rows`, `maxlength`, `trigger` = `none`\|`change` | `none` |
| `spin` | `text-single` + `xs:integer` or `xs:decimal` + `<range>` | `step` | `change` |
| `slider` | `text-single` + `xs:integer` + `<range>` (required) | `step`, `trigger` = `release`\|`change` | `release` |
| `date` / `time` / `datetime` | `text-single` + `xs:date` / `xs:time` / `xs:dateTime` | - | `change` |
| `checkbox` | `boolean` | - | `change` |
| `switch` | `boolean` | - | `change` |
| `dropdown` | `list-single` | - | `change` |
| `combo` | `list-single` + `<open/>` (free text allowed) | `maxlength` | `change` |
| `radio` | `list-single` | `columns` | `change` |
| `listbox` | `list-single` or `list-multi` | `rows` | `change` |
| `checklist` | `list-multi` | - | `change` |
| `jid` | `jid-single` (the client offers roster completion) | - | `change` |
| `jidlist` | `jid-multi` | - | `change` |
| `file` | `text-single` + `xs:anyURI`. The client uploads via XEP-0363 and submits the URL. | `accept` (MIME list), `maxsize` | `change` |
| *(any field)* | `fixed` | drawn as a `label` | - |

**Default widget** for an unplaced field, by type:

| Field type | Default widget |
|---|---|
| `text-single` | `edit` |
| `text-private` | `password` |
| `text-multi` | `textarea` |
| `boolean` | `checkbox` |
| `list-single` | `dropdown` |
| `list-multi` | `checklist` |
| `jid-single` | `jid` |
| `jid-multi` | `jidlist` |
| `fixed` | `label` |

An input sends an event only if it has an `event` attribute. `trigger` then says when. Without `event`, its value only travels inside other widgets' events. A widget/field combination that isn't in this table is invalid.

### 6.5 Media sources

| Scheme | Support | Rule |
|---|---|---|
| `cid:` | MUST | Fetched from the provider with XEP-0231 (`<data xmlns="urn:xmpp:bob" cid="..."/>` iq get). The client caches by cid and honours `max-age`. |
| `https:` | MAY, only with `#remote-media` | Fetched only after the user allows it for that provider. Fetching leaks the user's IP address to a third party. |
| anything else | MUST reject | No `file:`, `http:`, `data:` or `javascript:` |

- Image formats: PNG, JPEG, GIF (first frame). SVG is **not** allowed.
- Audio/video formats are up to the client's playback backend.
- Inside a data form field, the client SHOULD also render an XEP-0221 `<media>` element with these same rules.

---

## 7. Interaction

All stanzas pass through the user's XMPP server. It's left out of the diagram.

```mermaid
sequenceDiagram
    autonumber
    participant C as Client (alice@example.org/laptop)
    participant P as Provider (thermo@example.org/bot)

    Note over C,P: Discovery (section 4)
    C->>P: presence (directed)
    P-->>C: presence + caps
    C->>P: iq get disco#info (skipped if caps hash is cached)
    P-->>C: features incl. urn:xmpuhi:remote-ui:0
    C->>P: iq get disco#items node=remote-ui
    P-->>C: list of UIs

    Note over C,P: Session (section 7)
    C->>P: iq get: get-ui node=thermostat
    P-->>C: iq result: ui (session, rev=1, struct=1)
    C->>P: iq get: BoB data cid=... (for an image widget)
    P-->>C: iq result: BoB data (image bytes)
    C->>P: iq set: event source=up rev=1 + submit form
    P-->>C: iq result: patch rev=2
    P--)C: message headline: patch rev=3 (push)
    P--)C: message headline: ui rev=4 struct=4 (structural push)
    C->>P: iq set: close
    P-->>C: iq result
```

### 7.1 Open a UI

Before `get-ui`, the client MUST send a directed presence to the provider's full JID, unless they already share a presence subscription. Directed presence makes the server tell the provider automatically when the client goes offline (RFC 6121 §4.6), so the provider can clean up.

```xml
<iq type="get" to="thermo@example.org/bot" id="u1">
  <get-ui xmlns="urn:xmpuhi:remote-ui:0" node="thermostat"/>
</iq>
```

- The reply is an iq `result` with one `<ui>` (section 5).
- `node` MAY be omitted. The provider then picks its default UI.
- If the same client full JID already has a session for that node, the provider closes the old one first.

### 7.2 Events

```xml
<iq type="set" to="thermo@example.org/bot" id="u2">
  <event xmlns="urn:xmpuhi:remote-ui:0" session="48ff3e00a1b2c3d4" rev="1" source="up" name="temp_up">
    <x xmlns="jabber:x:data" type="submit">
      <field var="target"><value>21</value></field>
      <field var="note"><value>hello &lt;from&gt; Pascal &amp; uxmpp</value></field>
      <field var="eco"><value>1</value></field>
      <field var="room"><value>kitchen</value></field>
    </x>
  </event>
</iq>
```

| Attribute | Meaning |
|---|---|
| `source` | The `id` or `var` of the widget that fired |
| `name` | That widget's `event` value |
| `rev` | The client's current revision |
| `value` (table/image only) | The selected row key, or `x,y` of a click |

- The embedded **submit form carries the current value of every input field**, including `hidden` fields with their values unchanged (as in XEP-0004). That gives the provider a consistent snapshot, like a web form submit. `fixed` fields are not sent.
- Booleans use the XEP-0004 forms `0`/`1`/`false`/`true`.
- The reply is an iq `result`. It may be empty or contain one `<patch>`, which the client applies like any patch.
- **One event in flight per session.** The client MUST wait for the reply (or a 30 s timeout) before sending the next event. While waiting, repeated `change` events from the same widget are merged into one, keeping the latest value. This rate-limits the client and keeps events in order.
- A widget with `trigger="change"` reports while the user types or drags. The client SHOULD leave at least 80 ms between two events, so a fast change stays under the provider's flood limit.
- **What the provider sees.** Every event carries all field values, and with `trigger="change"` also half-typed text. Users should expect that a provider can follow what they enter in its UI, also before they press a button.

### 7.3 Patches (value changes)

```xml
<patch xmlns="urn:xmpuhi:remote-ui:0" session="48ff3e00a1b2c3d4" rev="2">
  <set id="temp" text="22 °C"/>
  <set var="target"><value>22</value></set>
  <set id="cam" src="cid:sha1+...@bob.xmpp.org"/>
  <options var="room">
    <option label="Kitchen"><value>kitchen</value></option>
    <option label="Garage"><value>garage</value></option>
  </options>
  <note type="info">Target saved</note>
</patch>
```

| Operation | Effect |
|---|---|
| `<set id=".." attr="..."/>` | Change attributes of a widget. Allowed: `text`, `title`, `label`, `visible`, `enabled`, `hint`, `style`, `value`, `min`, `max`, `src`, `alt`; on a `canvas` child also `x`, `y`, `w`, `h`; on a `canvas` also `width`, `height`. **Not** allowed: `id`, `var`, `event`, `trigger`. `id` may name an input by its `var`. |
| `<set var="..">` + `<value>`s | Replace a field's value(s). For a `chart`, `<set id>` may carry new `<series>` children. |
| `<options var="..">` | Replace the options of a list field |
| `<note type="info\|warn\|error">` | Show a short message, e.g. a status bar or toast (naming taken from XEP-0050) |

A patch never changes the structure. To change the structure, the provider sends a new full `<ui>` in the same session, with `rev` = previous + 1 and `struct` = that `rev`.

### 7.4 Pushes

At any time the provider may send a `<patch>`, or a full `<ui>` for structural changes, inside a message:

```xml
<message type="headline" to="client@example.org/laptop" from="thermo@example.org/bot">
  <patch xmlns="urn:xmpuhi:remote-ui:0" session="48ff3e00a1b2c3d4" rev="3">
    <set id="status" text="Saved at 11:14:59"/>
  </patch>
  <no-store xmlns="urn:xmpp:hints"/>
</message>
```

- `headline` plus `<no-store/>` means the server never stores it for later delivery. A stale update can't arrive hours late.
- A provider SHOULD NOT push more than 10 times per second per session.
- A client MAY render at a lower rate. It still applies every patch in order.

### 7.5 Revision rules

**The client** keeps `cur` (the last applied `rev`) and applies an incoming `<ui>`/`<patch>` as follows:

| Incoming `rev` | Action |
|---|---|
| `<= cur` | Ignore (duplicate or old) |
| `= cur + 1` | Apply, then `cur := rev` |
| `> cur + 1` | A gap. Discard the session state and send a new `get-ui`. |

XMPP delivers stanzas between two entities in order (RFC 6120 §10.1). That covers iq results and messages, so a gap means something went wrong, e.g. the provider restarted.

**The provider** accepts an event when `event.rev >= struct`, i.e. the client has seen the current structure. Value-only pushes the client hasn't seen yet do **not** invalidate its events. Otherwise it answers `<stale-ui/>`, and the client re-fetches. All submitted values are validated against the *current* field definitions anyway.

**Both sides change a field.** A provider whose own user works in the same UI (the live view of a designed UI) sends its changes as `<set var>`. An event with a `rev` older than that patch still carries the old value of that field: the provider SHOULD keep its own value for that field and accept the rest. When a client fetches the UI again from the same full JID without closing it, the provider SHOULD carry the entered values over to the new session.

**Edits in progress.** A field becomes *dirty* when the user changes it and stays dirty until it's sent in an event. A patch MUST NOT overwrite a dirty field that has keyboard focus. The client keeps the user's text. The next event submits it, and the provider's reply decides.

### 7.6 Closing

```xml
<iq type="set" to="thermo@example.org/bot" id="u9">
  <close xmlns="urn:xmpuhi:remote-ui:0" session="48ff3e00a1b2c3d4"/>
</iq>
```

The provider ends a session when any of these happens:
- the client sends `<close>`;
- it receives `unavailable` presence from the client's full JID;
- the session has been idle for 30 minutes (SHOULD);
- the provider restarts.

A provider can end a session itself with a push:

```xml
<closed xmlns="urn:xmpuhi:remote-ui:0" session="..." reason="shutdown|timeout|replaced|revoked"/>
```

Each session is bound to the **full JID** that opened it.

---

## 8. Errors

Errors use standard RFC 6120 stanza error conditions. Where more detail helps, an application condition in our namespace is added:

```xml
<iq type="error" id="u2" from="thermo@example.org/bot">
  <error type="modify">
    <not-acceptable xmlns="urn:ietf:params:xml:ns:xmpp-stanzas"/>
    <invalid-value xmlns="urn:xmpuhi:remote-ui:0" var="note" reason="too-long"/>
  </error>
</iq>
```

| Situation | Stanza condition | App condition | Client reaction |
|---|---|---|---|
| Requester not authorized for this provider/UI | `forbidden` | - | Show "access denied" |
| Unknown `node` | `item-not-found` | - | Show error |
| Unknown or expired session | `item-not-found` | `<unknown-session/>` | One automatic `get-ui` |
| Session belongs to another full JID | `forbidden` | `<not-session-owner/>` | Show error |
| `event.rev < struct` | `conflict` | `<stale-ui/>` | Automatic `get-ui` |
| `source` doesn't exist | `bad-request` | `<unknown-widget/>` | Log (client bug) |
| `name` doesn't match the widget's `event` | `bad-request` | `<bad-event/>` | Log |
| Invalid value | `not-acceptable` | `<invalid-value var=".." reason=".."/>` with `reason` = `read-only`, `too-long`, `not-an-option`, `not-boolean`, `datatype`, `out-of-range`, `duplicate`, `unknown-field` | Mark the field |
| `event`/`close` sent as `get` | `bad-request` | - | Log |
| Too many events | `resource-constraint` | - | Back off |
| Malformed payload | `bad-request` | - | Log |

**Atomicity:** the provider validates *all* values of an event before applying *any*. If one is invalid, nothing changes.

---

## 9. Client rules

### 9.1 Validation before rendering (all MUST)

| Check | Limit |
|---|---|
| Serialized `<ui>` size | <= 64 KiB |
| Layout nesting depth | <= 16 |
| Widgets | <= 500 |
| Form fields | <= 200 |
| Options per list field | <= 500 |
| Table rows x columns | <= 5,000 cells |
| Chart points (all series together) | <= 2,000 |
| `text`/`label`/`hint`/`title` length | <= 1,024 characters |
| Field value length | <= 64 KiB |
| Patch operations per patch | <= 200 |
| `canvas` size and child positions/sizes | <= 4096 px |
| Images | <= 256 KiB encoded, <= 4096 x 4096 px (checked from the header **before** decoding) |

The whole UI is rejected if it contains any of these:
- an unknown element or attribute value;
- a widget from an optional set the client didn't advertise;
- a widget/field-type mismatch, a duplicate `id`/`var`, or a `var` with no field;
- a URI scheme that isn't allowed.

A rejected UI is never partly rendered.

### 9.2 Trust rules (all MUST)

- An iq result/error is accepted only if its `from` equals the full JID the request went `to`.
- A push is accepted only if its `from` equals the session's provider full JID **and** its `session` is open **and** `rev` passes section 7.5.
- UIs are requested only from contacts in the user's roster. Pushes from other senders are dropped.
- Text from the provider is shown as **plain text** only. In LCL, `&` in captions is an accelerator marker, so set `ShowAccelChar := False` or double it to `&&`.
- `link` and `https:` media need user confirmation. Nothing is executed or opened automatically.

### 9.3 Being a good XMPP citizen (MUST)

The client answers:
- `disco#info` (its features and optional sets);
- `urn:xmpp:ping`;
- roster pushes;
- any other iq `get`/`set` with `service-unavailable`.

---

## 10. Provider rules

### 10.1 Authorization (MUST)

The provider serves a JID only if one of these holds:
- it has a mutual presence subscription (`both`) with the provider; or
- its bare JID is on the provider's allow-list.

Anyone else gets `forbidden` for `get-ui`, events and Level-1 commands. Disco MAY stay open.

### 10.2 Event validation (MUST, in this order, before any side effect)

1. The iq type is `set`.
2. The session exists, and its owner is the sender's full JID.
3. `rev >= struct`.
4. `source` exists, and `name` equals its `event`.
5. Every submitted field exists, is an input (not `fixed`), appears once, a `hidden` field still has the value the provider sent, matches its type, respects XEP-0122 datatype/range, `maxlength`, and the option list (unless `<open/>`).
6. Only then apply the change, increase `rev`, and reply.

### 10.3 Sessions

- Session ids are unpredictable (CSPRNG, >= 64 bits). Security still depends on binding sessions to the owner's full JID, not on the id being secret.
- A provider SHOULD limit each bare JID to 10 open sessions.

---

## 11. Conformance tests

Each test has an id. Tests live in `tests/` and are named after these ids.

**Provider tests (P-xx)**, run against each bot:

| Id | Test |
|---|---|
| P-01 | A normal event is accepted and the reply has the expected patch |
| P-02 | Made-up session id → `unknown-session` |
| P-03 | Event with `rev < struct` → `stale-ui` |
| P-04 | Event with `rev` older than a value push but `>= struct` → accepted |
| P-05 | Unknown `source` (e.g. `format_disk`) → `unknown-widget` |
| P-06 | Real widget with the wrong `name` → `bad-event` |
| P-07 | Value for a read-only or `fixed` field → `invalid-value read-only` |
| P-08 | Text longer than `maxlength` → `too-long` |
| P-09 | List value that wasn't offered → `not-an-option` |
| P-10 | Boolean value `maybe` → `not-boolean` |
| P-11 | Slider value outside its range → `out-of-range` |
| P-12 | The same field sent twice → `duplicate` |
| P-13 | Event sent as `get` → `bad-request` |
| P-14 | Another full JID using someone's session → `not-session-owner` |
| P-15 | A JID that isn't authorized → `forbidden` on `get-ui` and on the Level-1 command |
| P-16 | One bad value among good ones → nothing changes (atomicity) |
| P-17 | Client goes offline → its session is gone |
| P-18 | Event flood → `resource-constraint` |
| P-19 | The Level-1 command works and gives the same result as Level 2 |

**Client tests (C-xx)**, run against `bots/evil`:

| Id | Test |
|---|---|
| C-01 | UI over 64 KiB → rejected |
| C-02 | Depth 17 → rejected |
| C-03 | 501 widgets → rejected |
| C-04 | Unknown element → rejected |
| C-05 | Optional-set widget that wasn't advertised → rejected |
| C-06 | Widget/field-type mismatch → rejected |
| C-07 | Duplicate id → rejected |
| C-08 | `file:`/`javascript:` src → rejected |
| C-09 | Result with a spoofed `from` → ignored |
| C-10 | Push for an unknown session → ignored |
| C-11 | Old `rev` → ignored |
| C-12 | `rev` gap → re-fetch |
| C-13 | Image header claims 50000 x 50000 → rejected without decoding |
| C-14 | Bytes that aren't an image → rejected |
| C-15 | `https:` image without consent → not fetched |
| C-16 | `&`, `<` and long text in labels → shown literally |
| C-17 | Push flood → client stays responsive |
| C-18 | Patch to a focused, dirty field → user text kept |
| C-19 | Unknown iq → `service-unavailable` |
| C-20 | UI from a non-roster JID → not requested or rendered |

**Designer tests (D-xx)**: the client as a provider of a UI designed by its user for one contact (`tests/client/test_designer.py`):

| Id | Test |
|---|---|
| D-01 | The UI is listed (disco#items) only to the contact it was made for; a stranger sees nothing and gets `forbidden` |
| D-02 | `get-ui` returns a `canvas` with the designed positions |
| D-03 | A move becomes a `<patch>` with only the new position; an added widget becomes a new `<ui>` (`struct` = `rev`) |
| D-04 | Events are validated as in P-05..P-13 (range, options, `bad-event`, `unknown-widget`, `unknown-session`, `stale-ui`, `get`) |
| D-05 | `close` ends the session |
| D-06 | A viewer that does not advertise `#canvas` gets `feature-not-implemented` |
| D-07 | The same fields work as a Level-1 command |
| D-08 | The live view follows what the contact ticks, types (while typing) and drags; a cleared field shows empty |
| D-09 | A change made in the live view reaches the contact as `<set var>`; an event sent before seeing it does not undo it |
| D-10 | The contact's input survives a structural edit |
| D-11 | ...and a re-fetch, but not a `close` |
| D-12 | A refused event changes nothing in the live view |

**Contact tests (K-xx)**: the roster (RFC 6121) in the client (`tests/client/test_contacts.py`):

| Id | Test |
|---|---|
| K-01 | Add: roster entry with the name, subscription request sent, the contact's own request approved; ends as `both` |
| K-02 | Edit: new name on the server, subscription unchanged |
| K-03 | Remove: gone from the roster, subscriptions ended in both directions |
| K-04 | A request from a stranger is shown; accepting it makes both sides contacts |
| K-05 | Nothing is approved without an answer; declining sends `unsubscribed` and adds nothing |
| K-06 | An address that is not `name@server` is refused |

---

## Appendix A - Suggested LCL mapping (non-normative)

| Widget | LCL control |
|---|---|
| `window` | the hosting `TPanel` in the main form (title shown in a header) |
| `vbox` / `hbox` / `grid` | `TPanel` with `ChildSizing` (`Layout`, `ControlsPerLine`) |
| `group` | `TGroupBox` |
| `tabs` / `tab` | `TPageControl` / `TTabSheet` |
| `scroll` | `TScrollBox` |
| `canvas` | `TPanel` without `ChildSizing`, fixed by `Constraints`; children by `SetBounds` |
| `label` | `TLabel` (`ShowAccelChar := False`, `WordWrap`) |
| `separator` | `TBevel` |
| `button` | `TButton` |
| `progress` | `TProgressBar` |
| `image` | `TImage` (`Proportional`, `Stretch`) |
| `link` | `TLabel` styled as a link |
| `table` | `TStringGrid` |
| `chart` | `TChart` + `TLineSeries`/`TBarSeries` (TAChart, ships with Lazarus) |
| `edit` | `TEdit` |
| `password` | `TEdit` with `PasswordChar` |
| `textarea` | `TMemo` |
| `spin` | `TSpinEdit` / `TFloatSpinEdit` |
| `slider` | `TTrackBar` |
| `date` / `time` / `datetime` | `TDateEdit` / `TTimeEdit` (EditBtn unit) |
| `checkbox` | `TCheckBox` |
| `switch` | `TToggleBox` |
| `dropdown` | `TComboBox` (`csDropDownList`) |
| `combo` | `TComboBox` (`csDropDown`) |
| `radio` | `TRadioGroup` |
| `listbox` | `TListBox` (`MultiSelect` for `list-multi`) |
| `checklist` | `TCheckListBox` |
| `jid` / `jidlist` | `TComboBox` with roster completion / `TListBox` + add/remove buttons |
| `audio` / `video` | play button that hands a downloaded temp file to an external player (`mpv`); libVLC later |
| `file` | `TButton` + `TOpenDialog`, then XEP-0363 upload |

All remote controls share **one** handler per event kind (`OnClick`, `OnChange`, ...). Each control is mapped back to its widget id through a dictionary, not through `Tag` casts.
