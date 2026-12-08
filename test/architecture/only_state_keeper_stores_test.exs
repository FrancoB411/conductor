defmodule Conductor.Architecture.OnlyStateKeeperStoresTest do
  @moduledoc """
  Only the StateKeeper calls `Repo` and reads or writes the `card_states` table (guides/architecture/boundary.md,
  rule 11). The `boundary` compiler keeps every module outside Runtime from `Repo`; this test keeps the other modules
  of Runtime from it, and names each file that breaks the rule.
  """

  use ExUnit.Case, async: true

  # The StateKeeper, the schema of its table, and the Repo itself. The application starts the Repo, and names it
  # only as a child; Oban reads it from config, not from a file of lib/.
  @allowed [
    "lib/conductor/runtime/state_keeper.ex",
    "lib/conductor/runtime/state_keeper/grants.ex",
    # The StateKeeper's helper for the `card_states` table (conductor#196) and the `session_ends` table (conductor#117).
    "lib/conductor/runtime/state_keeper/card_table.ex",
    # The StateKeeper's helper for the `stops` table: only the StateKeeper's StopRecorder calls it (conductor#53).
    "lib/conductor/runtime/state_keeper/stop_table.ex",
    # The StateKeeper's helper for the `review_scores` and `refactor_lists` tables: only the StateKeeper's ScoreRecorder
    # calls it (conductor#210).
    "lib/conductor/runtime/state_keeper/refactor_table.ex",
    # The StateKeeper's helper for the `refusals` table: only the StateKeeper's RefusalRecorder calls it, and CardTable
    # deletes the rows of a Done Card (conductor#222).
    "lib/conductor/runtime/state_keeper/refusal_table.ex",
    # The StateKeeper's helper for the `actions` table, the Action log: only the StateKeeper and its StopRecorder call
    # it (conductor#59).
    "lib/conductor/runtime/state_keeper/action_table.ex",
    # The StateKeeper's helper for the `session_states` table, the state of each AI session from its hooks: only the
    # StateKeeper's SessionStates calls it (conductor#121).
    "lib/conductor/runtime/state_keeper/session_table.ex",
    # The StateKeeper's helpers for the `merge_times` table, the merge history, and the `measures` table, the
    # Performance measures: only the StateKeeper's PerformanceRecorder calls them (conductor#94).
    "lib/conductor/runtime/state_keeper/merge_table.ex",
    "lib/conductor/runtime/state_keeper/measure_table.ex",
    # The StateKeeper's helper for the `burn_downs` table, the daily burn-down of the roadmap milestone: only the
    # StateKeeper's ProgressView calls it (conductor#182).
    "lib/conductor/runtime/state_keeper/burn_down_table.ex",
    # The StateKeeper's helper for the `settings` table, the runtime Settings: only the StateKeeper's EngineerQueue and
    # Settings call it (conductor#203).
    "lib/conductor/runtime/state_keeper/setting_table.ex",
    # The remover of Oban's jobs table, which reads it through `Oban.Repo` (guides/architecture/capacity.md, rule 3;
    # conductor#196).
    "lib/conductor/runtime/oban_unique_job/remover.ex",
    "lib/conductor/runtime/storage/card_state.ex",
    "lib/conductor/runtime/storage/grant.ex",
    "lib/conductor/runtime/storage/grant_use.ex",
    "lib/conductor/runtime/storage/repo.ex",
    "lib/conductor/application.ex"
  ]

  @doc "True when `source` calls `Repo`, or names the `card_states` table or its schema."
  def stores?(source), do: source =~ ~r/\bRepo\.\w|\bCardState\b|card_states/

  test "no module but the StateKeeper calls Repo or names the card_states table" do
    breaks =
      for file <- Path.wildcard("lib/**/*.{ex,exs}"),
          file not in @allowed,
          stores?(File.read!(file)),
          do: file

    assert breaks == [],
           "Only the StateKeeper may store, and these files do:\n" <> Enum.join(breaks, "\n")
  end

  test "stores?/1 finds a call of Repo and a use of the table" do
    assert stores?("Repo.all(Foo)")
    assert stores?("alias Conductor.Runtime.Storage.CardState")
    assert stores?(~s|from(s in "card_states")|)
    refute stores?("alias Conductor.Runtime.StateKeeper")
  end
end
