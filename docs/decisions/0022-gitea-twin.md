# 0022: The Tests Drive the Real Gitea Adapter Through One Gitea Twin

**Date:** Wed 2026-12-02

**Status:** accepted. The Owner chose the design on conductor#63 (comment 45179), and confirmed it in the Engineer's
chat: "ONE real HTTP twin for the whole suite, served by Bandit on a local port at suite start".

## Context

Most Stops of Cards on Tue 2026-12-01 were bugs between Conductor and Gitea, not inside one function. The tests
covered Gitea in two separate halves:

- `Conductor.Adapters.GitHost.Fake` holds state, but it replaces the Gitea Adapter. No test ran the real HTTP code in a flow.
- The cassettes run the real HTTP code, but one call at a time, with no state between calls.

The Owner asked for a twin: a stateful copy of Gitea that the real Gitea Adapter calls, with only its base URL
changed.

## Decision

1. **One Gitea twin for the suite.** `test/test_helper.exs` starts it once. Bandit serves the twin's Plug router on a
   free local port, and the test config points the Gitea Adapter's `url` at it. The real Gitea Adapter sends real
   HTTP. Every process (a test, the StateKeeper, a Command's job) reaches the twin with no setup.
2. **The twin is test code.** It lives in `test/support/adapters/git_host/gitea/twin.ex` and `test/support/adapters/git_host/gitea/twin/`
   ([ADR 0016](0016-no-test-helpers-in-lib.md)). It answers only the Gitea routes that the Gitea Adapter calls. A new
   Gitea call of the Adapter adds its route to the twin in the same pull request.
3. **Each test makes its own test repository.** The Cards, pull requests and CI results of a test live under its own
   repository, so tests run at the same time and never share data.
4. **One org and one Board for all tests.** The Owner's design gave each Board test its own org. The Gitea Adapter
   reads its org from the app's config, which every test shares, so an org per test would make each Board test
   `async: false`. Each Card call of the Adapter names its own repository or its own issue id, so a shared Board
   keeps the tests apart. Only `cards_in/1` lists the Cards of every test; a test reads its own Cards.
5. **A verified fake.** `Conductor.Adapters.GitHost.Gitea.Twin.Contract` sends each recorded real call of `test/cassettes` to a seeded
   twin, and compares the status and the type of each field that the Gitea Adapter reads. Scenario 3 of conductor#63
   fails on a difference, and names the cassette.
6. **Fail loud.** A call the twin does not know gets 501, with a message that names the call.
7. **Failures on demand.** `Conductor.Adapters.GitHost.Gitea.Twin.fail/3` makes the next call of one route about one Card answer 500, 404, or
   no answer before the Adapter's `receive_timeout` (1 s in the tests).
8. **The cassette tests stay as they are, and `async: true`.** The Gitea Adapter's Req adapter in the tests is
   `Conductor.Adapters.GitHost.Gitea.Twin.Route`. It sends a request to the twin, except in a test that runs in
   `Conductor.Adapters.GitHost.Gitea.Cassette.with_gitea_stub/2`: that test's requests go to its `Req.Test` stub, at the real Gitea's url, which
   the cassette holds.
9. **`Conductor.Adapters.GitHost.Fake` stays.** The tests that use it keep it. A later Card moves them to the twin and deletes it.

## Alternatives

- **A Plug router behind `Req.Test`, with state in one Agent per test** (comment 45028). Rejected by the Owner: each
  process that is not the test process needs `Req.Test.allow/3`, and no real HTTP runs.
- **Bypass, one server per test.** Rejected: a new dependency, and the base URL in the shared config forces
  `async: false`.
- **A real Gitea in a container.** Rejected in [ADR 0004](0004-gitea-adapter.md), and slow to start.

## Consequences

- A change of the Gitea Adapter that breaks the Draft-to-Done flow fails scenario 2 of conductor#63. Three test
  breaks of the Adapter each failed it: the move without `column_id`, the merge without `Do`, and a pull request read
  that never sees the merge.
- The twin can drift from Gitea only in what no cassette records. A new Gitea call needs its cassette and its twin
  route in the same pull request.
- The walking skeleton against the twin changes the app's config (`git_host`), so its feature module runs
  `async: false`, as `conductor_15_test.exs` does.
