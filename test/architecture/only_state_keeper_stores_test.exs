defmodule Conductor.Architecture.OnlyStateKeeperStoresTest do
  @moduledoc """
  Only the StateKeeper calls `Repo` (guides/architecture/boundary.md, rule 11). The `boundary` compiler keeps every
  module outside Runtime from `Repo`; this test keeps the other modules of Runtime from it, and names each file that
  breaks the rule.
  """

  use ExUnit.Case, async: true

  # The StateKeeper, the schema of its table, and the Repo itself. The application starts the Repo, and names it
  # only as a child; Oban reads it from config, not from a file of lib/.
  @allowed [
    "lib/conductor/runtime/state_keeper.ex",
    "lib/conductor/runtime/state_keeper/grants.ex",
    # The StateKeeper's helper for the `session_ends` table (conductor#117) and the jobs of a Card (conductor#196).
    "lib/conductor/runtime/state_keeper/card_table.ex",
    # The StateKeeper's helper for the `stops` table: only the StateKeeper's StopRecorder calls it (conductor#53).
    "lib/conductor/runtime/state_keeper/stop_table.ex",
    # The StateKeeper's helper for the `review_scores` and `refactor_lists` tables: only the StateKeeper's ScoreRecorder
    # calls it (conductor#210).
    "lib/conductor/runtime/state_keeper/refactor_table.ex",
    # The Deploys that failed, for the change failure rate (conductor#671).
    "lib/conductor/runtime/state_keeper/failed_deploy_table.ex",
    # The StateKeeper's helper for the `actions` table, the Action log: only the StateKeeper and its StopRecorder call
    # it (conductor#59).
    "lib/conductor/runtime/state_keeper/action_table.ex",
    # The StateKeeper's helper for the `refusals` table, the counts of the refusals: only the StateKeeper's
    # ScoreRecorder calls it (conductor#761).
    "lib/conductor/runtime/state_keeper/refusal_table.ex",
    # The StateKeeper's helper for the `session_states` table, the state of each AI session from its hooks: only the
    # StateKeeper's SessionStates calls it (conductor#121).
    "lib/conductor/runtime/state_keeper/session_table.ex",
    # The StateKeeper's helper for the `measures` table, the Performance measures: only the StateKeeper's
    # PerformanceRecorder calls it (conductor#94).
    "lib/conductor/runtime/state_keeper/measure_table.ex",
    # The StateKeeper's helper for the `settings` table, the runtime Settings: only the StateKeeper's EngineerQueue and
    # Settings call it (conductor#203).
    "lib/conductor/runtime/state_keeper/setting_table.ex",
    # The remover of Oban's jobs table, which reads it through `Oban.Repo` (guides/architecture/capacity.md, rule 3;
    # conductor#196).
    "lib/conductor/runtime/oban_unique_job/remover.ex",
    # The helper of ObanUniqueJob that keeps the result of each run in its job, in Oban's jobs table, which
    # ObanUniqueJob owns (guides/architecture/capacity.md, rule 3; conductor#545).
    "lib/conductor/runtime/oban_unique_job/log.ex",
    # The start of the work puts back each job that lost its process, in Oban's jobs table, before Oban starts
    # (conductor#696).
    "lib/conductor/runtime/oban_unique_job/put_back.ex",
    "lib/conductor/runtime/storage/grant.ex",
    "lib/conductor/runtime/storage/grant_use.ex",
    "lib/conductor/runtime/storage/repo.ex",
    "lib/conductor/application.ex"
  ]

  @doc "True when `source` calls `Repo`."
  def stores?(source), do: source =~ ~r/\bRepo\.\w/

  test "no module but the StateKeeper calls Repo" do
    breaks =
      for file <- Path.wildcard("lib/**/*.{ex,exs}"),
          file not in @allowed,
          stores?(File.read!(file)),
          do: file

    assert breaks == [],
           "Only the StateKeeper may store, and these files do:\n" <> Enum.join(breaks, "\n")
  end

  test "stores?/1 finds a call of Repo" do
    assert stores?("Repo.all(Foo)")
    refute stores?("alias Conductor.Runtime.StateKeeper")
  end
end
