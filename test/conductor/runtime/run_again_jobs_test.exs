defmodule Conductor.Runtime.RunAgainJobsTest do
  @moduledoc """
  A request to run a Check again (conductor#204): the `CheckRanAgain` Event keys the fix that the CommandPicker picks
  with the time of the request, so ObanUniqueJob keeps it once more. TellEngineer names its commit as a param of its
  own, so the time of the request never reaches the commit (conductor#574).
  """

  # Not async: ObanUniqueJob writes to the shared sandbox, and the test Engineer is a named process.
  use ExUnit.Case, async: false
  import Ecto.Query, only: [from: 2]

  alias Conductor.Commands.TellEngineer
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.CheckRanAgain
  alias Conductor.FakeAISession
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Scope

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Conductor.Adapters.GitHost.Fake)
    start_supervised!(FakeAISession)
    {:ok, card: "conductor##{System.unique_integer([:positive])}"}
  end

  defp jobs(card, command),
    do:
      Repo.all(
        from(job in Oban.Job,
          where: fragment("json_extract(?, '$.card')", job.args) == ^card,
          where: fragment("json_extract(?, '$.command')", job.args) == ^command,
          select: job.args
        )
      )

  test "each request keeps the fix once more, and no other Command", %{card: card} do
    changed = %CardChanged{
      card: card,
      stage: :build,
      fix: :tell_engineer,
      fingerprint: "abc",
      column: "Review",
      head: "abc",
      failed_commits: ["abc"]
    }

    [again] = CheckRanAgain.of([changed], %{again: "100"})
    [later] = CheckRanAgain.of([changed], %{again: "200"})

    for event <- [changed, changed, again, again, later],
        do: :ok = EventBus.publish(event)

    # ObanUniqueJob keys each tell by its commit, and each request adds its time (conductor#574).
    assert ["v1:" <> _ = plain, again_100, again_200] =
             jobs(card, "tell_engineer") |> Enum.map(& &1["fingerprint"]) |> Enum.sort()

    assert again_100 == plain <> ":again-100"
    assert again_200 == plain <> ":again-200"

    assert [%{"again" => "100", "commit" => "abc"}] =
             Enum.filter(jobs(card, "tell_engineer"), &(&1["fingerprint"] == again_100))

    # The move is no fix: only the CardChanged hands it, once. The CardChanged starts no Engineer: the Build queue does
    # (conductor#203).
    assert jobs(card, "start_engineer") == []
  end

  test "TellEngineer tells the red commit it names, and a job kept before conductor#574 tells nothing",
       %{
         card: card
       } do
    FakeAISession.start(card, "first prompt")

    assert TellEngineer.run(Scope.system(), %{card: card, commit: "c0ffee1"}) == :ok
    # A job of the older form named the commit only in its key, so its params hold the Card alone.
    assert TellEngineer.run(Scope.system(), %{card: card}) == :ok

    assert for({^card, commit} <- FakeAISession.prompts(), do: commit) == ["c0ffee1"]
  end
end
