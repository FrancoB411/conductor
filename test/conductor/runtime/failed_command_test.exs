defmodule Conductor.Runtime.FailedCommandTest do
  @moduledoc """
  The boundaries of the rule that newer work of a Card supersedes its failed Command (conductor#649): a start of its
  Engineer before the failure keeps the failure, and a push counts only from the second after the last try.
  """

  # Not async: ObanUniqueJob writes to the shared sandbox.
  use ExUnit.Case, async: false

  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.StateKeeper.StopTable
  alias Conductor.Runtime.StateKeeper.StopView

  @starts ~w(start_engineer restart_engineer)
  @tried ~U[2026-12-21 07:11:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, card: "conductor##{System.unique_integer([:positive])}"}
  end

  describe "StopTable.failed_cards/1" do
    test "a start of the Engineer before the failure keeps the failure", %{card: card} do
      started(card, DateTime.add(@tried, -60))
      failed(card)

      assert %{command: "tell_engineer", stopped?: true} = failure(card)
    end

    test "a start of the Engineer after the failure ends the failure", %{card: card} do
      failed(card)
      started(card, DateTime.add(@tried, 60))

      assert failure(card) == nil
    end
  end

  describe "StopView.of/2 with a push" do
    test "a push in the same second as the last try keeps the failure", %{card: card} do
      assert conductor_error(card, DateTime.to_unix(@tried)) =~ "tell_engineer"
    end

    test "a push one second after the last try ends the failure", %{card: card} do
      assert conductor_error(card, DateTime.to_unix(@tried) + 1) == nil
    end
  end

  defp started(card, at),
    do:
      CommandJobs.completed(
        %{command: :restart_engineer, card: card, fingerprint: card <> ":restart-1"},
        at
      )

  defp failed(card),
    do:
      CommandJobs.discarded(
        %{command: :tell_engineer, card: card, fingerprint: card <> ":tell-1"},
        @tried,
        "{:error, :not_running}"
      )

  defp failure(card) do
    {:ok, failed} = StopTable.failed_cards(@starts)
    failed[card]
  end

  # The `conductor-error` text of the view of `card`, whose failed `tell_engineer` had its last try at `@tried`, and
  # whose pull request had its newest push at `pushed_at`.
  defp conductor_error(card, pushed_at) do
    pull_request = %PullRequest{card: card, number: 1, head: "commit-2", pushed_at: pushed_at}

    failed = %{
      command: "tell_engineer",
      tries: 3,
      error: "{:error, :not_running}",
      stopped?: true,
      at: @tried
    }

    known = %{
      cards: %{card => %{facts: %{pull_request: pull_request}, walk: nil}},
      engineers: %{},
      green: %{},
      unreported: %{},
      no_ci_started_after: 600,
      merge_budget: :unknown,
      waiting: :unknown,
      errors: %{card => failed},
      acting: %{},
      ended: %{},
      started: %{}
    }

    StopView.of(card, known).conductor_error
  end
end
