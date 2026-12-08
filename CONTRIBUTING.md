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
- **Push the submodule branch to the fork first**, then commit the updated submodule pointer in this repo. Otherwise the pointer names a commit nobody else can fetch.
- The submodule points at our fork, [YanekHay/uxmpp](https://github.com/YanekHay/uxmpp) (HTTPS, so cloning needs no keys). Upstream is `norayr/uxmpp`; each finished branch becomes a pull request there.
- One-time setup to push from the submodule (use your own SSH host alias):
  ```bash
  cd vendor/uxmpp
  git remote add fork git@github.com:YanekHay/uxmpp.git
  git push -u fork <branch>
  ```
- Merged so far: U0, U1, U2, U4 ([norayr/uxmpp PR #1](https://github.com/norayr/uxmpp/pull/1), `e43a94e`). After a merge: sync the fork's `master`, delete the branch, and move the submodule to the merge commit. Status of every item: [PLAN §4.1](docs/01-plan/PLAN.md#41-progress).

## Tests

| Kind | Where | Run |
|---|---|---|
| Provider conformance (P-xx) | `tests/provider/test_pXX_*.py` | `pytest` |
| Client unit tests (parser, session) | `client/tests/` (fpcunit) | `lazbuild client/tests/runtests.lpi && client/tests/runtests` |
| Client conformance (C-xx) | `tests/client/` against `bots/evil` | see [tests/README.md](tests/README.md) |

Name tests after their spec id so a failure points straight at the rule.
