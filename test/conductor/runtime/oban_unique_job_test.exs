defmodule Conductor.Runtime.ObanUniqueJobTest do
  @moduledoc """
  ObanUniqueJob runs the Command module of each Command name it keeps (conductor#64). It still runs a move Card
  Command kept in the old form, with the column only in the fingerprint, and the StateKeeper counts those jobs.
  """

  # Not async: ObanUniqueJob writes to the shared sandbox.
  use ExUnit.Case, async: false
  use Mimic

  alias Conductor.Commands.MergePullRequest
  alias Conductor.Commands.MoveCard
  alias Conductor.Commands.TellEngineer
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, card: "conductor##{System.unique_integer([:positive])}"}
  end

  # Unit: the params each Command module gets from the job's args.
  test "the merge gets its commit, and the tell gets the red commit", %{card: card} do
    expect(MergePullRequest, :run, record(:merge))

    expect(TellEngineer, :run, record(:tell))

    merge = %{
      "command" => "merge_pull_request",
      "card" => card,
      "fingerprint" => "abc",
      "head" => "abc"
    }

    tell = %{"command" => "tell_engineer", "card" => card, "fingerprint" => "c0ffee1"}

    assert ObanUniqueJob.perform(%Oban.Job{args: merge}) == :ok
    assert ObanUniqueJob.perform(%Oban.Job{args: tell}) == :ok
    assert_received {:merge, %{card: ^card, head: "abc"}}
    assert_received {:tell, %{card: ^card, commit: "c0ffee1"}}
  end

  # Unit: the old form of the move, kept before conductor#64, reads its column out of the fingerprint.
  test "a move Card Command in the old form moves the Card into the column of its fingerprint", %{
    card: card
  } do
    for {stage, column} <- [draft: "Draft", build: "Build", review: "Review", done: "Done"] do
      expect(MoveCard, :run, record(:moved))
      job = %{"command" => "move_card", "card" => card, "fingerprint" => "#{card}:#{stage}"}

      assert ObanUniqueJob.perform(%Oban.Job{args: job}) == :ok
      assert_received {:moved, %{card: ^card, column: ^column}}
    end
  end

  # Integration: the jobs on the test database.
  test "the StateKeeper counts the move Card Commands in the old form that ObanUniqueJob has not run",
       %{card: card} do
    assert StateKeeper.old_form_moves() == 0

    old = %{command: :move_card, card: card, fingerprint: "#{card}:review"}
    new = %{command: :move_card, card: card, fingerprint: "#{card}:done", column: "Done"}
    :ok = ObanUniqueJob.enqueue(old)
    :ok = ObanUniqueJob.enqueue(new)

    :ok =
      ObanUniqueJob.enqueue(%{command: :start_engineer, card: card, fingerprint: "#{card}:start"})

    assert StateKeeper.old_form_moves() == 1
  end

  # Integration: the API tells a kept Command from a dropped repeat (conductor#97).
  test "a second Command of the same Card, name and fingerprint is dropped, and enqueue/1 says so",
       %{card: card} do
    start = %{command: :start_engineer, card: card, fingerprint: "#{card}:start_engineer"}
    assert ObanUniqueJob.enqueue(start) == :ok
    assert ObanUniqueJob.enqueue(start) == :dropped
    assert ObanUniqueJob.enqueue(%{start | fingerprint: "#{card}:other"}) == :ok
  end

  # A run/2 that sends its params to the test process, tagged `tag`.
  defp record(tag) do
    fn %Scope{}, params ->
      send(self(), {tag, params})
      :ok
    end
  end
end
