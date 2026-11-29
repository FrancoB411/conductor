# 0006: The Build Fails on Copied Code and on a Module With Too Many Jobs, and Shows Hints on Code That Nothing Calls

**Date:** Sun 2026-11-29

## Context

`dendral/conductor#23`: the Owner reviews every Conductor pull request and finds copied code, a module with a second job, and code that nothing calls by eye. The boundary compiler and the Credo rules of conductor#5 do not find them. Three tools can:

- Credo's `DuplicatedCode` check. It gives 0 issues on `master` (default mass 40).
- Credo's `ModuleDependencies` check. It gives 4 issues on `master` (default maximum 10), all on modules that connect the parts of the app: `lib/conductor/application.ex`, `lib/conductor_web.ex`, `lib/conductor_web/endpoint.ex` and `lib/conductor_web/components/core_components.ex`.
- The `mix_unused` compiler (0.4.1). It gives about 90 hints in `lib/` in `dev`. Most are false: it does not see the calls from HEEx templates, from the router or from a supervisor, and it does not see the calls from the tests.

## Decision

1. **`DuplicatedCode` fails the build,** with its default mass of 40.
2. **`ModuleDependencies` fails the build** on a module with more than 10 dependencies. It leaves out the tests and the 4 modules above by file path (the check's `files: %{excluded: [...]}`). These modules only connect the app, so their job is to use many modules. The check's own `excluded_paths` parameter compares a pattern with the folder of the file, not the file, so it cannot leave out one file.
3. **`mix_unused` shows hints and never fails the build.** It runs first in the compilers of `dev` and `test`, with `severity: :hint`. With `:warning`, `mix compile --warnings-as-errors` in `mix precommit` and CI would fail on each hint. Its `unused` list in `mix.exs` leaves out the names that Phoenix, Ecto, Swoosh and Gettext make or call by name. This is the first of the two steps in `guides/architecture/changing-code.md`: a warning first, a failure later.

## Alternatives

- **`mix_unused` fails the build now.** Rejected: the false hints would need a long ignore list that goes out of date.
- **Raise the maximum of `ModuleDependencies` to 25.** Rejected: one limit for the connecting modules would let every other module grow to 25.

## Consequences

- A pull request with copied code or a module with more than 10 dependencies cannot pass `mix precommit` or CI.
- The hints of `mix_unused` stay in the build output. The hints in `test/support/` stay too. A later Card makes `mix_unused` fail the build, after the Owner and the TechLead read the hints that remain.
