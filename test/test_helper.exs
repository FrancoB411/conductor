# capture_log: Cabbage logs each step; the log shows only for a failed test.
# exclude: the laws of conductor#64 need Lean; the laws job runs them with `MIX_ENV=laws mix test --only laws`.
ExUnit.start(capture_log: true, exclude: [:laws])

# Mimic: list each module a test replaces a function of, one `Mimic.copy` line each, before the first test runs.
# Example: Mimic.copy(Req)
Mimic.copy(Conductor.Commands.FreshStart)
Mimic.copy(Conductor.Commands.MergePullRequest)
Mimic.copy(Conductor.Commands.MoveCard)
Mimic.copy(Conductor.Commands.StartEngineer)
Mimic.copy(Conductor.Commands.TellEngineer)
Mimic.copy(Req)

Ecto.Adapters.SQL.Sandbox.mode(Conductor.Runtime.Storage.Repo, :manual)

# The custom Credo checks (credo/checks/, .credo.exs) are not part of the app; their tests (test/credo/checks/) load
# them here, once. In `mix precommit` the `credo` task has started Credo already, so the result is not matched.
_started = Application.ensure_all_started(:credo)
for file <- Enum.sort(Path.wildcard("credo/checks/*.ex")), do: Code.require_file(file)
