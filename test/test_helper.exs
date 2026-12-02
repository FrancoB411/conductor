# capture_log: Cabbage logs each step; the log shows only for a failed test.
ExUnit.start(capture_log: true)

# Mimic: list each module a test replaces a function of, one `Mimic.copy` line each, before the first test runs.
# Example: Mimic.copy(Req)
Mimic.copy(Req)

# The Gitea twin, for the whole suite: the Gitea Adapter's url points at it (test/support/adapters/git_host/gitea/twin.ex, conductor#63).
:ok = Conductor.Adapters.GitHost.Gitea.Twin.start()

Ecto.Adapters.SQL.Sandbox.mode(Conductor.Runtime.Storage.Repo, :manual)

# The custom Credo checks (credo/checks/, .credo.exs) are not part of the app; their tests (test/credo/checks/) load
# them here, once. In `mix precommit` the `credo` task has started Credo already, so the result is not matched.
_started = Application.ensure_all_started(:credo)
for file <- Enum.sort(Path.wildcard("credo/checks/*.ex")), do: Code.require_file(file)
