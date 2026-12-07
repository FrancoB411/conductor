defmodule Conductor.Features.Conductor73Test do
  # dendral/conductor#73: Conductor redraws ROADMAP-GRAPH.md from the dependencies of the open Cards. The steps drive the
  # real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), whose answers the contract
  # test keeps the same as the recorded real Gitea answers of test/cassettes.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter and the roadmap repo in the app's config, and the
  # StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-73.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors

  @file_path "ROADMAP-GRAPH.md"
  @branch "roadmap-graph"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)

    # Each scenario has a repository of its own, so the StateKeeper sees a new graph in each.
    repo = "roadmap-#{System.unique_integer([:positive])}"
    saved = Application.get_env(:conductor, :roadmap)

    Application.put_env(:conductor, :roadmap,
      repo: repo,
      branch: @branch,
      path: @file_path,
      milestone: "Feature parity"
    )

    on_exit(fn -> Application.put_env(:conductor, :roadmap, saved) end)

    a = Twin.add_card(repo)
    Twin.put_milestone(a, "Feature parity")
    b = Twin.add_card(repo)
    Twin.put_milestone(b, "Feature parity")
    {:ok, %{repo: repo, a: a, b: b}}
  end

  # Scenario: A new dependency redraws the graph

  defgiven ~r/^Card A has no dependency\z/, _, %{repo: repo, a: a, b: b} do
    reconcile()
    graph = graph(repo)
    assert layer(graph, a) == 0
    assert layer(graph, b) == 0
    refute graph =~ arrow(b, a)
    :ok
  end

  defwhen ~r/^the Owner makes Card A depend on Card B\z/, _, %{a: a, b: b} do
    Twin.depend(a, b)
    reconcile()
    :ok
  end

  defthen ~r/^ROADMAP-GRAPH.md on the roadmap-graph branch shows an arrow from B to A, and A one layer after B\z/,
          _,
          %{repo: repo, a: a, b: b} do
    graph = graph(repo)
    assert graph =~ arrow(b, a)
    assert layer(graph, b) == 0
    assert layer(graph, a) == 1
  end

  # Scenario: A merge redraws the graph

  defgiven ~r/^Card A depends on Card B\z/, _, %{repo: repo, a: a, b: b} do
    Twin.depend(a, b)
    reconcile()
    assert layer(graph(repo), a) == 1
    :ok
  end

  defwhen ~r/^Card B merges and closes\z/, _, %{b: b} do
    Twin.close(b)
    reconcile()
    :ok
  end

  defthen ~r/^the graph has no node for B, and A moves up one layer\z/, _, %{
    repo: repo,
    a: a,
    b: b
  } do
    graph = graph(repo)
    refute graph =~ b
    assert layer(graph, a) == 0
  end

  # Scenario: No change, no write

  defgiven ~r/^the dependencies did not change since the last graph\z/,
           _,
           %{repo: repo, a: a, b: b} do
    Twin.depend(a, b)
    reconcile()
    {:ok, %{branch: Twin.branch(repo, @branch)}}
  end

  defwhen ~r/^the reconcile runs\z/, _, _ do
    reconcile()
    reconcile()
    :ok
  end

  defthen ~r/^Conductor writes nothing\z/, _, %{repo: repo, branch: branch} do
    assert Twin.branch(repo, @branch) == branch
    assert Twin.pulls(repo) == []
  end

  # Scenario: A cycle is named

  defgiven ~r/^Card A depends on Card B and Card B depends on Card A\z/, _, %{a: a, b: b} do
    Twin.depend(a, b)
    Twin.depend(b, a)
    :ok
  end

  defwhen ~r/^Conductor computes the graph\z/, _, _ do
    reconcile()
    :ok
  end

  defthen ~r/^ROADMAP-GRAPH.md names the cycle and both Cards\z/, _, %{repo: repo, a: a, b: b} do
    [_before, cycles] = String.split(graph(repo), "## Cycles\n", parts: 2)
    assert cycles =~ ~r/^- .*#{Regex.escape(a)}.*#{Regex.escape(b)}.* wait on each other/m
  end

  # One tick of the Poller for the roadmap: the GitHost Sensor reads the dependencies, and ObanUniqueJob runs each
  # Command picked.
  defp reconcile do
    :ok = Sensors.GitHost.read_dependencies()
    Oban.drain_queue(queue: :default)
  end

  defp graph(repo),
    do: Twin.file(repo, @branch, @file_path) || flunk("no #{@file_path} on #{@branch}")

  # The arrow of the mermaid graph from `from` to `to`.
  defp arrow(from, to), do: "#{node_id(from)} --> #{node_id(to)}"

  defp node_id(card), do: String.replace(card, ~r/[^A-Za-z0-9]/, "_")

  # The layer of the section that lists `card`.
  defp layer(graph, card) do
    [layer] =
      for section <- String.split(graph, "\n## Layer ") |> tl(),
          [number, rest] = String.split(section, "\n", parts: 2),
          list = rest |> String.split("\n## ") |> hd(),
          String.contains?(list, "- #{card}:"),
          do: String.to_integer(number)

    layer
  end
end
