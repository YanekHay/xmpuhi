# Contributing

## Ground rules

1. **The spec decides.** If code and [SPEC.md](docs/02-spec/SPEC.md) disagree, the code is wrong, or the spec gets changed **first**, in the same PR, with a note in the spec's status line.
2. **Every rule has a test.** Each MUST in SPEC §9/§10 maps to a P-xx or C-xx test. A new rule means a new test id.
3. **Never weaken security to make something work.** Don't turn off certificate verification, raise limits silently, or skip validation "for now".

## Branches and PRs

- `main` always builds and passes tests. No direct pushes.
- Branch names: `<area>/<short-topic>`, e.g. `uxmpp/tls13-autoretry`, `client/renderer-core`, `bots/thermostat`, `spec/rev-rules`.
- Every PR is reviewed by the other teammate.

## Commits

```
<area>: <what changed, imperative>

<why, and how it was verified (test id, trace, manual steps)>
```

Areas: `uxmpp`, `client`, `bots`, `tests`, `spec`, `docs`, `server`, `scripts`.

## uxmpp changes

uxmpp lives in [vendor/uxmpp](vendor/uxmpp) as a submodule, so it can be offered upstream.

- Fix things **inside the submodule** on a branch of our fork. Use **one fix per commit**, in uxmpp's own style. Each commit message says how the bug was reproduced and how the fix was verified (PLAN §4).
- Then commit the updated submodule pointer in this repo.
- Until our fork exists, the submodule points at `norayr/uxmpp`. To switch it:
  ```bash
  git submodule set-url vendor/uxmpp git@github.com:<owner>/uxmpp.git
  git submodule sync && git -C vendor/uxmpp fetch
  ```

## Tests

| Kind | Where | Run |
|---|---|---|
| Provider conformance (P-xx) | `tests/provider/test_pXX_*.py` | `pytest` |
| Client unit tests (parser, session) | `client/tests/` (fpcunit) | `lazbuild client/tests/runtests.lpi && client/tests/runtests` |
| Client conformance (C-xx) | `tests/client/` against `bots/evil` | see [tests/README.md](tests/README.md) |

Name tests after their spec id so a failure points straight at the rule.
