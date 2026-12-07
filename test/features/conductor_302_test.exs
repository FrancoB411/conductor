defmodule Conductor.Features.Conductor302Test do
  # dendral/conductor#302: the roadmap graph draws only the open Cards of the Feature parity milestone, and its first
  # line counts the milestone, so the graph is the burn-down to feature parity. The steps drive the real Gitea Adapter
  # through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter and the roadmap repo in the app's config, and the
  # StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-302.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors

  @file_path "ROADMAP-GRAPH.md"
  @branch "roadmap-graph"
  @milestone "Feature parity"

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
      milestone: @milestone
    )

    on_exit(fn -> Application.put_env(:conductor, :roadmap, saved) end)
    {:ok, %{repo: repo}}
  end

  # Scenario: A Card outside the milestone has no node

  defgiven ~r/^an open Card of the conductor repo with no milestone\z/, _, %{repo: repo} do
    outside = Twin.add_card(repo)
    inside = parity_card(repo)

    # The Card of the milestone waits on the Card outside it, so the graph names that Card in its list.
    Twin.depend(inside, outside)
    {:ok, %{outside: outside, inside: inside}}
  end

  defwhen ~r/^Conductor redraws the roadmap graph\z/, _, _ do
    redraw()
    :ok
  end

  defthen ~r/^the graph has no node for it\z/, _, %{repo: repo, outside: outside, inside: inside} do
    [mermaid, rest] = String.split(graph(repo), "\n```\n", parts: 2)
    assert mermaid =~ node_id(inside)
    refute mermaid =~ node_id(outside)
    refute rest =~ "## Layer 0\n\n- #{outside}:"

    # No dependency hides: the list under the graph names the Card outside the milestone and the Card that waits on it.
    [_before, list] = String.split(rest, "## Waits on Cards outside the milestone\n\n", parts: 2)

    assert list =~
             ~r/\A- #{Regex.escape(outside)}: .*, which #{Regex.escape(inside)} waits on\.\n/
  end

  # Scenario: The graph counts the milestone

  defgiven ~r/^the milestone holds 45 Cards, 37 closed\z/, _, %{repo: repo} do
    cards = for _ <- 1..45, do: parity_card(repo)
    Enum.each(Enum.take(cards, 37), &Twin.close/1)
    {:ok, %{open: Enum.drop(cards, 37)}}
  end

  defthen ~r/^its first line says "(?<line>[^"]+)"\z/, %{line: line}, %{repo: repo} do
    assert first_line(repo) == line
  end

  # Scenario: A merge redraws the count

  defgiven ~r/^the graph says 8 open\z/, _, %{repo: repo} do
    cards = for _ <- 1..10, do: parity_card(repo)
    Enum.each(Enum.take(cards, 2), &Twin.close/1)
    redraw()
    assert first_line(repo) == "#{@milestone}: 2 of 10 closed, 8 open."
    {:ok, %{open: Enum.drop(cards, 2)}}
  end

  defwhen ~r/^a Card of the milestone closes\z/, _, %{open: [card | _]} do
    Twin.close(card)
    redraw()
    {:ok, %{closed: card}}
  end

  defthen ~r/^the graph says 7 open\z/, _, %{repo: repo, closed: closed} do
    assert first_line(repo) == "#{@milestone}: 3 of 10 closed, 7 open."
    refute graph(repo) =~ closed <> ":"
  end

  # A new open Card of the repo in the Feature parity milestone.
  defp parity_card(repo) do
    card = Twin.add_card(repo)
    Twin.put_milestone(card, @milestone)
    card
  end

  # One tick of the Poller for the roadmap: the GitHost Sensor reads the dependencies, and ObanUniqueJob runs each
  # Command picked.
  defp redraw do
    :ok = Sensors.GitHost.read_dependencies()
    Oban.drain_queue(queue: :default)
  end

  # The text of the graph file on its branch; the redraw wrote it.
  defp graph(repo) do
    assert text = Twin.file(repo, @branch, @file_path)
    text
  end

  defp first_line(repo), do: repo |> graph() |> String.split("\n", parts: 2) |> hd()

  defp node_id(card), do: String.replace(card, ~r/[^A-Za-z0-9]/, "_")
end
