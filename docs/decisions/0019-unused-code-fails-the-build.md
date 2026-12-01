# 0019: The Build Fails on a Public Function of lib/ That No Code of lib/ Calls

**Date:** Tue 2026-12-01

**Status:** accepted. The Owner decided it on conductor#56: "go with it. We can see the ramifications later." It
replaces item 3 of [0006](0006-code-simple-checks.md) and items 3 and 4 of [0016](0016-no-test-helpers-in-lib.md).

## Context

`mix_unused` showed hints only (ADR 0006), and the Engineers did not act on them: the Owner found a test helper in
`lib/` by eye (ADR 0016). ADR 0016 then added a test that ran the analysis of `mix_unused` with two lists of
exceptions. That test used modules that `mix_unused` does not make public.

The `dev` compile of `master` gave 20 hints. Each one was of one of these kinds:

- **A true entry point (5).** Code outside `lib/` calls it: `Release.migrate/0` and `rollback/2` (an operator, with
  `bin/conductor eval`), two `start_link/1` (a supervisor), and `Authorizer.Policy.Checks.role/3` (LetMe, by name).
- **An argument for the tests (8).** The tests passed a cassette plug (`req_options`) or a prompt folder as a last
  argument with a default. Production never passed it. `mix_unused` reads such a function as one export at its full
  arity, and records each call at the short arity, so it reports the function as unused. This hit the 6 functions of
  the Gitea module, `Prompts.fill/3` and `ExampleClient.version/2`. The Card named the dispatch through `host()` of the
  GitHost Adapter as the cause of the Gitea hints. It was not: `mix_unused` leaves out the callbacks of a behaviour, so
  it sees no problem with `host()`.
- **Code that only tests called (6).** `Sensors.Board.read/1`, `GitHost.column/1`, `EventBus.subscribe/0`,
  `StateKeeper.stage/1` and `facts/1`, and `Scope.for_account/2`.
- **A function that only its own module called (1).** `Boundaries.Declare.expansion/2`.

## Decision

1. **`mix_unused` fails the build.** The `unused` list of `mix.exs` sets `severity: :warning`, and `mix compile
   --warnings-as-errors` fails on each warning. The warning names the function, its file and its line.
2. **The check runs in the `dev` compile only.** In `test`, `mix_unused` counts a call from `test/support/` as a caller,
   so a test helper hides a test-only function of `lib/`. It would also report each helper of `test/support/` that
   only the `.exs` tests call. The compilers of `test` leave out `:unused`. `mix precommit` and CI run `env MIX_ENV=dev
   mix compile --warnings-as-errors`, which compiles `lib/` alone.
3. **The `unused` list holds only true entry points and the names that a framework makes or calls by name.** Each line
   has its reason in a comment right above it. `test/features/conductor_56_test.exs` fails on a line with no comment.
4. **No argument for the tests only.** A setting that a test changes comes from the app's config. The Gitea module reads
   `req_options` and `page_size` from config, and `config/test.exs` sends each request to `Req.Test`, which replays the
   cassette that the test stubs for its own process, so the contract tests stay async. `Prompts.fill/2` reads its
   folder from config.
5. **Code that only tests call lives in `test/support/`** (ADR 0016, items 1 and 2). The reads of the StateKeeper and
   the EventBus are in `test/support/state_keeper_reads.ex`, and the column read of one Card is
   `Conductor.BoardActions.read_column/1`. The tests build a Scope of an Account as a struct. `ExampleClient` is gone,
   as its own docs said: the app has a real client, the Gitea module.
6. **The test of ADR 0016 is gone.** The `dev` compile does all it did. Its other check, which failed on a listed
   function that has a caller now, is gone too: the list is short, and the TechLead reads it in review.

## Alternatives

- **`severity: :error`.** Rejected: it would fail each compile in `dev`, also an `iex -S mix` while the Engineer works.
  With `:warning`, only `--warnings-as-errors` fails, as for every other warning.
- **The check in `test`, with `test/support/` left out of the calls.** Rejected: `mix_unused` has no setting for it,
  and the code would use its modules that are not public, as the test of ADR 0016 did.
- **An exception on the list for each argument for the tests.** Rejected by the Owner: the list holds only entry
  points.
- **`@doc export: true` on a function.** `mix_unused` skips such a function. Rejected: the Owner reads each exception in
  one place, the list of `mix.exs`.

## Consequences

- A pull request with a public function of `lib/` that no code of `lib/` calls cannot pass `mix precommit` or CI.
- `mix precommit` and CI compile the app a second time, in `dev`. The first run in CI builds the `dev` dependencies.
- `Conductor.MixProject.compilers/1` and `elixirc_paths/1` are public, so the test of conductor#56 reads the settings
  of `dev`.
- The tests that set the prompt folder, the page size of Gitea, or the Gitea module as the GitHost are `async: false`.
- The callback `column/1` of the GitHost Adapter stays. Only the tests call it now, through `BoardActions.read_column/1`.
  `mix_unused` leaves out callbacks, so the build does not find it.
