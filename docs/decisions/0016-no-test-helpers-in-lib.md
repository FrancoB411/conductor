# 0016: Production Code in lib/ Holds No Test Helpers

**Date:** Tue 2026-12-01

**Status:** accepted. The Owner decided it in the TechLead chat.

## Context

The pull request of conductor#34 added the function `Conductor.Prompts.check/1` to `lib/`. The function finds a prompt file with a slot that Conductor does not fill. Only the tests called it. The release of Conductor carried it, and no production code used it.

The Owner read the pull request and said: "We don't want test helpers in production code. this is basic software engineering."

The repo already had the right place for such code. `mix.exs` compiles `test/support/` only in the `test` environment, and `test/support/prompt_text.ex` holds the other prompt check of conductor#34.

The `mix_unused` compiler already shows a hint for each public function that no module of `lib/` calls ([ADR 0006](0006-code-simple-checks.md)). A hint never fails the build, so the Engineer and the TechLead did not see this one.

## Decision

1. **Production code in `lib/` holds no test helpers.** Code that only tests call lives in `test/support/`.
2. **A public function in `lib/` needs a caller in `lib/`.** When only its own module calls it, the Engineer makes it private. A test then calls the public function that uses it, or reads what that function does.
3. **A test fails when a public function in `lib/` has no caller in another module of `lib/`.** The test `test/architecture/no_test_helpers_in_lib_test.exs` runs the analysis of `mix_unused` on the calls of `lib/` only, with the `unused` list of `mix.exs`. The test names the function, its file and its line.
4. **The test holds two lists, each line with its reason.** The first list names the functions that code calls by name, so `mix_unused` cannot see the call: a function with a default argument, a function that a behaviour or the release calls, and `start_link/1` of a supervised process. The second list names the test-only code that was in `lib/` before this decision. A Card that touches such a file moves the function or gives it a caller in `lib/`, and deletes its line. The test fails when a line names a function that has a caller now, so each list only gets shorter.

## Alternatives

- **The review alone enforces the rule.** Rejected: the Owner found this case by eye, after the TechLead called the pull request ready.
- **`mix_unused` fails the build.** Rejected for now, as in ADR 0006: in `test`, `mix_unused` counts each call from `test/support/` as a caller, and in `dev` it gives false hints with no list of reasons.

## Consequences

- The pull request of conductor#34 moves the slot check to `test/support/prompt_slots.ex`. `Conductor.Prompts.fill/3` now refuses a prompt file with a slot that Conductor does not fill. The test fills each prompt file, so the test uses the slot list of `lib/` and holds no copy of it.
- The same pull request makes `ClaudeCode.commands/1` private. Its tests now read the commands from the log of the stand-in `tmux` and from the clone.
- The test uses modules of `mix_unused` that its documentation does not make public. A new version of `mix_unused` can break the test. A `shortcut:` comment in the test names this risk and the fix.
- The rule lives in `engineering-guidelines.md`, section 1, as the Owner asked: "That should be in the engineering guidelines." The file belongs to `dendral/app-template`, and the TechLead adds the rule there first (app-template#28, [pull request](https://git.dendral.net/dendral/app-template/pulls/29)). Conductor's copy of the file gets the rule when the TechLead copies the merged file to every app. `AGENTS.md` does not repeat the rule.
