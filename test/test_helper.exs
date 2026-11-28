# capture_log: Cabbage logs each step; the log shows only for a failed test.
ExUnit.start(capture_log: true)

# Mimic: list each module a test replaces a function of, one `Mimic.copy` line each, before the first test runs.
# Example: Mimic.copy(Req)
Mimic.copy(Req)

Ecto.Adapters.SQL.Sandbox.mode(Conductor.Runtime.Storage.Repo, :manual)
