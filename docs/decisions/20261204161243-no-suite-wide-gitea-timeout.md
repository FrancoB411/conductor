# No suite-wide timeout for the Gitea calls of the tests

## Context

Item 7 of [0022](0022-gitea-twin.md) let the Gitea twin fail on demand with no answer before the Gitea Adapter's
`receive_timeout`. To make that one test fast, `config/test.exs` set `receive_timeout: 1_000` for every Gitea call of
the whole suite. The Gitea Adapter sends with `retry: false` and raises when no answer comes. In CI, on a busy runner,
one twin answer took more than 1 second: `Gitea.add/2` and `Gitea.pull_request/1` raised `Req.TransportError`, and a
rerun on the same code passed (conductor#140). The timeout test itself failed the other way on a busy machine.

## Decision

This record replaces item 7 of 0022 for the timeout only.

- No test config sets a `receive_timeout` for all Gitea calls. Req's default applies.
- The Gitea twin fails on demand with a status only: `500` or `404`. The `:timeout` fault kind is gone.
- A later test of a Gitea timeout sets a short timeout for its own process only, never for the whole suite.

## Consequences

- A Gitea adapter test passes or fails on the code, not on the speed of the machine.
- No test covers what the Gitea Adapter does when Gitea gives no answer. A Card adds one if the Owner wants it.
- The feature test of conductor#140 runs the Gitea calls that flaked 50 times with a busy loop on each scheduler,
  and checks that the config sets no `receive_timeout`.
