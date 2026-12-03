# 0023: Lean Checks the Laws of the CommandPicker for Every Event, Through Lynx

**Date:** Wed 2026-12-02

**Status:** accepted, as a trial. The TechLead wrote conductor#64 on the Owner's go ("Just write a card for us to try
it"). The Owner picked where Lean comes from, the text of law 2, and the expand and contract of the move Card Command
(conductor#64, comments 45029, 45180 and 45185). 30 days after the merge, the Owner keeps or drops Lynx.

## Context

The CommandPicker decides what Conductor does to a Card: start an Engineer, tell it, merge, or move. A unit test
checks some Events. A proof checks every Event. Lynx (version 0.2) translates Elixir code into Lean, and Lean checks a
proof that a law holds for every input that the law's `requires:` accepts.

The first text of law 2 was "at most two Commands". Lynx made the law a function, and that function returned `false`
for one Event: a Card in Build, with the fix `start_engineer`, the column Draft and two failed commits gives three
Commands. The Owner changed the law ("already doing its job! Excellent.").

## Decision

1. **Three laws, in `test/laws/support/command_picker_laws.ex`.** No merge without the caller's permission. At most
   three Commands, and no two of the same kind. A move carries the column of its Stage as its own value.
2. **Their Lean proofs, in `test/laws/support/lean/CommandPickerLemmas.lean`.** Each law's proof is one line that
   names a theorem of that file. Each namespace of the file names the laws that rest on its lemmas, so
   `Conductor.Laws.verify/0` names the right law when a lemma fails.
3. **Nix gives Elan, and `lean-toolchain` gives one Lean.** `flake.nix` adds `elan`. The file `lean-toolchain` holds
   the Lean that Lynx needs (4.36.0), and Elan installs exactly that one. The CI job `laws` installs Nix in the
   Elixir image of the other jobs and runs in `nix develop`, so CI and the workstation run the same Elixir, Erlang and
   Lean.
4. **The laws have their own Mix env, `laws`.** The compile of Lynx builds Lean with `lake`, so only the env `laws`
   has Lynx, and only it compiles `test/laws/support/`; `config/laws.exs` imports `test.exs`. The jobs `test` and
   `code-scan` stay free of Lean. `test/test_helper.exs` excludes the tag `:laws`, and `MIX_ENV=laws mix test --only
   laws --timeout 600000` in `nix develop` runs the laws, as the CI job `laws` does; the first run downloads Lean.
5. **The CommandPicker stays inside what Lynx translates.** It takes the Card by a pattern, not `event.card` (Elixir
   compiles a dot access to a call into its compiler). It joins a fingerprint with `<>`, not `"#{...}"` (the String.Chars
   protocol brings every implementation of the app). It ranks the Stages with function clauses, not `Enum` (the clause
   for any Enumerable brings every Enumerable of the app, DBConnection with it). A Stage outside the four now gives no
   move; before, it gave a move into a `nil` column.
6. **One list holds the Command names.** `Conductor.Core.CommandNames` lists them. The CommandPicker reads each name
   from it when it compiles. ObanUniqueJob has one `perform/1` clause for each name, and `Conductor.Runtime.CommandModules`
   runs the module of that name; it fails to compile when its map of modules does not hold exactly the names of the
   list. No job text becomes an atom.
7. **The move Card Command carries its column (expand).** No module reads the column out of the fingerprint.
   ObanUniqueJob still runs a move kept in the old form, with the column only in the fingerprint, in a clause tagged
   `shortcut: old-form move Card Commands, removed by conductor#79`. The StateKeeper counts the old-form moves that
   ObanUniqueJob has not run yet in `old_form_moves/0`, which conductor#79 reads. When it is 0, conductor#79 removes the clause and
   the count (contract).
   See [0027](0027-cancel-old-form-moves-at-deploy.md): conductor#79 cancels the old-form moves at the deploy and waits
   on no count.

## Consequences

- A change to the CommandPicker that breaks a law fails the CI job `laws`, and the job names the law.
- A change to the CommandPicker, to Elixir, to Erlang or to Lynx can change the translated Lean, and then a proof must
  change with it. The TechLead counts these proof changes for the 30-day review.
- The job `laws` downloads Nix packages and Lean on a cold cache, so it is the slowest job of CI.
- The proofs evaluate the translated code with `simp` after a case split on the inputs. This keeps each proof short,
  but a new clause of the CommandPicker adds cases to split.
- If the trial fails, StreamData property tests of the same three laws are the cheap fallback: they check many Events,
  not every Event.
