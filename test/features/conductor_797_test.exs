defmodule Conductor.Features.Conductor797Test do
  # dendral/conductor#797: Conductor asks Gitea which Cards changed since its last read, and reads the dependencies of
  # those Cards only. The real GitHost Sensor (`Sensors.GitHost.read_dependencies/0`) reads the Gitea twin through the
  # real Gitea Adapter, the StateKeeper keeps the graph, and the steps read it as the Progress page does
  # (`StateKeeper.roadmap/0`). The twin counts each request, and gives each Card that changes the time of its own clock.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process, and the test names the GitHost Adapter and the roadmap in the app's
  # config.
  use Cabbage.Feature, async: false, file: "conductor-797.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors.GitHost, as: GitHostSensor
  alias Conductor.Runtime.StateKeeper

  @milestone "v0.3.0"
  @a "conductor#1"
  @b "conductor#2"
  @blocker "conductor#3"

  setup tags do
    # `setup_sandbox/1` restarts the StateKeeper, as a start does.
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    saved = Application.get_env(:conductor, :roadmap)
    on_exit(fn -> Application.put_env(:conductor, :roadmap, saved) end)

    Application.put_env(:conductor, :roadmap,
      repo: "conductor",
      milestone: @milestone,
      branch: "roadmap-graph",
      path: "ROADMAP-GRAPH.md"
    )

    for card <- [@a, @b, @blocker], do: Twin.put_card(card)
    Twin.hold_milestone("conductor", 29, @milestone, [@a, @b, @blocker])
    :ok
  end

  # Scenario: Nothing changed

  defgiven ~r/^Conductor read every Card once\z/, _, _ do
    read()
    {:ok, %{before: roadmap()}}
  end

  defwhen ~r/^the next pass runs and no Card changed\z/, _, _ do
    {:ok, %{requests: read()}}
  end

  defthen ~r/^Conductor sends Gitea at most 3 requests\z/, _, %{requests: requests} do
    assert length(requests) <= 3, inspect(requests)
    :ok
  end

  defthen ~r/^the roadmap and the milestones show the same as before\z/, _, %{before: before} do
    assert map_size(before.graphs[@milestone]) == 3
    assert roadmap() == before
    :ok
  end

  # Scenario: A person links a blocker on Gitea's website

  defwhen ~r/^the Owner links a blocker to a Card on Gitea's website\z/, _, _ do
    Twin.depend(@a, @blocker)
    :ok
  end

  defthen ~r/^the next pass reads the dependencies of that Card\z/, _, _ do
    # Gitea updates both Cards of a link.
    assert dependencies(read()) == [@a, @blocker]
    :ok
  end

  defthen ~r/^the milestone graph shows the new link\z/, _, _ do
    assert roadmap().graphs[@milestone][@a].blockers == [@blocker]
    :ok
  end

  # Scenario: A blocker closes

  defgiven ~r/^a Card that waits on a blocker\z/, _, _ do
    Twin.depend(@a, @blocker)
    read()
    assert roadmap().cards[@a].waits_on == [@blocker]
    :ok
  end

  defwhen ~r/^the blocker closes\z/, _, _ do
    Twin.close(@blocker)
    :ok
  end

  defthen ~r/^after the next pass the Card no longer waits on it\z/, _, _ do
    # The search gave the state of the blocker: Conductor does not read the waiting Card again.
    assert dependencies(read()) == [@blocker]
    assert roadmap().cards[@a].waits_on == []
    refute roadmap().graphs[@milestone][@blocker].open
    :ok
  end

  # Scenario: A new Card

  defwhen ~r/^the TechLead files a Card in an open milestone\z/, _, _ do
    Twin.put_card("conductor#4")
    Twin.put_milestone("conductor#4", @milestone)
    :ok
  end

  defthen ~r/^after the next pass the milestone shows the Card and its new count\z/, _, _ do
    assert roadmap().milestones[@milestone].open == 3
    read()
    assert %{open: true} = roadmap().graphs[@milestone]["conductor#4"]
    assert roadmap().milestones[@milestone].open == 4
    :ok
  end

  # Scenario: Gitea did not answer for a while

  defgiven ~r/^two Cards changed while Conductor could not reach Gitea\z/, _, _ do
    read()
    Twin.title(@a, "The new title of A")
    Twin.fail_board(:search_issues, 500)
    assert_raise MatchError, &GitHostSensor.read_dependencies/0
    Twin.title(@b, "The new title of B")
    Twin.fail_board(:search_issues, 500)
    assert_raise MatchError, &GitHostSensor.read_dependencies/0
    :ok
  end

  defwhen ~r/^the next pass succeeds\z/, _, _ do
    {:ok, %{requests: read()}}
  end

  defthen ~r/^it reads both Cards\z/, _, %{requests: requests} do
    assert dependencies(requests) == [@a, @b]
    graph = roadmap().graphs[@milestone]
    assert {graph[@a].title, graph[@b].title} == {"The new title of A", "The new title of B"}
    :ok
  end

  # Scenario: A deleted Card

  defgiven ~r/^a Card that a person deleted in Gitea\z/, _, _ do
    Twin.depend(@a, @blocker)
    read()
    Twin.delete(@blocker)
    :ok
  end

  defwhen ~r/^the full read of the hour runs\z/, _, _ do
    Twin.pass_time(3600)
    read()
    :ok
  end

  defthen ~r/^no graph shows that Card\z/, _, _ do
    refute inspect(roadmap()) =~ @blocker
    assert Map.keys(roadmap().graphs[@milestone]) == [@a, @b]
    :ok
  end

  # One pass of the GitHost Sensor, and the requests that it sent to Gitea.
  defp read do
    {:ok, requests} = Twin.requests(&GitHostSensor.read_dependencies/0)
    requests
  end

  defp dependencies(requests),
    do: Enum.sort(for {:dependencies, card} <- requests, do: card)

  defp roadmap do
    {:ok, roadmap} = StateKeeper.roadmap()
    roadmap
  end
end
