# capture_log: Cabbage logs each step; the log shows only for a failed test.
# exclude: the laws of conductor#64 need Lean; the laws job runs them with `MIX_ENV=laws mix test --only laws`.
# The checks on the real Claude Code need claude, tmux and a login, which CI lacks: `mix test --only real_claude`.
# A pending stub names a Card that is not built yet (conductor#138, test/support/pending_feature.ex): `mix test --only
# pending` lists what is left, and the Card turns its stubs into real tests.
ExUnit.start(capture_log: true, exclude: [:laws, :real_claude, :pending])

# Mimic: list each module a test replaces a function of, one `Mimic.copy` line each, before the first test runs.
# Example: Mimic.copy(Req)
Mimic.copy(Conductor.Inputs.API.Queries.WhoAmI)
Mimic.copy(Conductor.Commands.FreshStart)
Mimic.copy(Conductor.Commands.MergePullRequest)
Mimic.copy(Conductor.Commands.MoveCard)
Mimic.copy(Conductor.Commands.RedrawRoadmap)
Mimic.copy(Conductor.Commands.ReportChange)
Mimic.copy(Conductor.Commands.ReviewCode)
Mimic.copy(Conductor.Commands.ReportDelay)
Mimic.copy(Conductor.Commands.PostChecks)
Mimic.copy(Conductor.Commands.ShowState)
Mimic.copy(Conductor.Commands.StartEngineer)
Mimic.copy(Conductor.Commands.StopEngineer)
Mimic.copy(Conductor.Commands.TellEngineer)
Mimic.copy(Conductor.Commands.WriteSettings)
Mimic.copy(Req)
Mimic.copy(Conductor.Inputs.API.Queries.WhoAmI)

# The Gitea twin, for the whole suite: the Gitea Adapter's url points at it (test/support/adapters/git_host/gitea/twin.ex, conductor#63).
# Each new Card's text passes SpecValid (conductor#199).
:ok = Conductor.Adapters.GitHost.Gitea.Twin.start(card_body: Conductor.Test.CardText.valid())

Ecto.Adapters.SQL.Sandbox.mode(Conductor.Runtime.Storage.Repo, :manual)

# The custom Credo checks (credo/checks/, .credo.exs) are not part of the app; their tests (test/credo/checks/) load
# them here, once. In `mix precommit` the `credo` task has started Credo already, so the result is not matched.
_started = Application.ensure_all_started(:credo)
for file <- Enum.sort(Path.wildcard("credo/checks/*.ex")), do: Code.require_file(file)
