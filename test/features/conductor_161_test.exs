defmodule Conductor.Features.Conductor161Test do
  # dendral/conductor#161: a roadmap redraw writes ROADMAP-GRAPH.md on its own branch, roadmap-graph, so master moves
  # only for real work. The steps drive the real Gitea Adapter through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter and the roadmap repo in the app's config, and the
  # StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-161.feature"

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
    c = Twin.add_card(repo)
    Twin.put_milestone(c, "Feature parity")
    Twin.commit_file(repo, "README.md", "# Roadmap repo\n")
    {:ok, %{repo: repo, a: a, b: b, c: c}}
  end

  # Scenario: A redraw writes the graph on its branch and master does not move

  defgiven ~r/^an open Card pull request that is current with master\z/, _, %{repo: repo, a: a} do
    redraw()
    Twin.open_pull_request(a, "c0ffee1", ["lib/a.ex"])
    {:ok, %{master: Twin.branch(repo, "master"), pull: Twin.pull_request(a), before: drawn(repo)}}
  end

  defwhen ~r/^a dependency of an open Card changes and Conductor redraws the graph\z/,
          _,
          %{a: a, b: b} do
    Twin.depend(a, b)
    redraw()
    :ok
  end

  defthen ~r/^ROADMAP-GRAPH.md on the roadmap-graph branch holds the new graph\z/,
          _,
          %{repo: repo, b: b, before: before} do
    # The Card's dependency is the one arrow of the new graph, and the graph before it had none.
    assert arrows(before) == []
    assert [arrow] = arrows(drawn(repo))
    assert arrow =~ String.replace(b, ~r/[^A-Za-z0-9]/, "_")
    :ok
  end

  defthen ~r/^master has no new commit, and the pull request is still current with master\z/,
          _,
          %{repo: repo, a: a, master: master, pull: pull} do
    assert Twin.branch(repo, "master") == master
    refute Map.has_key?(master, @file_path)
    assert Twin.pull_request(a) == pull
    assert %{state: "open", merged: false} = pull
  end

  # Scenario: A redraw opens no pull request

  defgiven ~r/^the dependencies of the open Cards change three times\z/, _, _ do
    :ok
  end

  defwhen ~r/^Conductor redraws the graph each time\z/, _, %{repo: repo, a: a, b: b, c: c} do
    graphs =
      for {card, blocker} <- [{a, b}, {b, c}, {c, a}] do
        Twin.depend(card, blocker)
        redraw()
        drawn(repo)
      end

    {:ok, %{graphs: graphs}}
  end

  defthen ~r/^Conductor opens no pull request for the graph\z/, _, %{repo: repo, graphs: graphs} do
    assert Twin.pulls(repo) == []
    # Each change drew a new graph, so Conductor wrote three times.
    assert graphs |> Enum.uniq() |> length() == 3
    assert List.last(graphs) =~ "## Cycles"
  end

  # Scenario: The first redraw makes the branch

  defgiven ~r/^no roadmap-graph branch\z/, _, %{repo: repo} do
    assert Twin.branch(repo, @branch) == nil
    :ok
  end

  defwhen ~r/^Conductor redraws the graph\z/, _, _ do
    redraw()
    :ok
  end

  defthen ~r/^Conductor makes the branch from master and writes the file on it\z/, _, %{
    repo: repo,
    a: a
  } do
    branch = Twin.branch(repo, @branch)
    master = Twin.branch(repo, "master")
    assert branch["README.md"] == master["README.md"]
    assert drawn(repo) =~ a
    refute Map.has_key?(master, @file_path)
  end

  # The GitHost Sensor reads the dependencies, and ObanUniqueJob runs the redraw that the CommandPicker picks.
  defp redraw do
    :ok = Sensors.GitHost.read_dependencies()
    Oban.drain_queue(queue: :default)
  end

  # The arrow lines of the mermaid graph of `text`.
  defp arrows(text), do: for([line] <- Regex.scan(~r/^  \w+ --> \w+\n/m, text), do: line)

  # The text of the graph file on the roadmap-graph branch, or nil.
  defp drawn(repo), do: Twin.file(repo, @branch, @file_path)
end
