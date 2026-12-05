defmodule Conductor.Runtime.ObanUniqueJobTest do
  @moduledoc """
  ObanUniqueJob runs the Command module of each Command name it keeps (conductor#64). It runs only the move Card
  Command that carries its column (conductor#79).
  """

  # Not async: ObanUniqueJob writes to the shared sandbox.
  use ExUnit.Case, async: false
  use Mimic

  alias Conductor.Commands.MergePullRequest
  alias Conductor.Commands.MoveCard
  alias Conductor.Commands.TellEngineer
  alias Conductor.Runtime.ObanUniqueJob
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

    # A run again of CIGreen keys the tell with the time of the request, so the commit has its own arg (conductor#204).
    tell = %{
      "command" => "tell_engineer",
      "card" => card,
      "fingerprint" => "c0ffee1:again-1764800000",
      "commit" => "c0ffee1"
    }

    assert ObanUniqueJob.perform(%Oban.Job{args: merge}) == :ok
    assert ObanUniqueJob.perform(%Oban.Job{args: tell}) == :ok
    assert_received {:merge, %{card: ^card, head: "abc"}}
    assert_received {:tell, %{card: ^card, commit: "c0ffee1"}}
  end

  # Unit: the move gets the column that the Command carries.
  test "a move Card Command moves the Card into the column it carries", %{card: card} do
    for {stage, column} <- [draft: "Draft", build: "Build", review: "Review", done: "Done"] do
      expect(MoveCard, :run, record(:moved))

      job = %{
        "command" => "move_card",
        "card" => card,
        "fingerprint" => "#{card}:#{stage}",
        "column" => column
      }

      assert ObanUniqueJob.perform(%Oban.Job{args: job}) == :ok
      assert_received {:moved, %{card: ^card, column: ^column}}
    end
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
