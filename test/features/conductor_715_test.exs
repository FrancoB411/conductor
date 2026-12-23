defmodule Conductor.Features.Conductor715Test do
  # dendral/conductor#715: the row of a finished milestone names each repo whose milestone of that title is still open,
  # with a link to it. It keeps the rule "A finished milestone that is still open names each repo that holds it open".
  #
  # The real GitHost Sensor reads the Gitea twin through the real Gitea Adapter (`Sensors.GitHost.read_dependencies/0`),
  # the StateKeeper keeps the `Dependencies` Fact, and the scenarios open the page through the real Endpoint
  # (Phoenix.LiveViewTest). The browser test opens the page that Conductor serves (Conductor.MenuBrowser), and presses
  # the link at 1440 px and at 390 px (test/visual/still_open.spec.mjs).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter and the roadmap milestone in the app's config, and
  # the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-715.feature"

  import ConductorWeb.DisplayLoads, only: [loaded: 1]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors.GitHost, as: GitHostSensor
  alias Conductor.MenuBrowser
  alias Conductor.Runtime.StateKeeper

  @endpoint ConductorWeb.Endpoint

  # The browser test builds the assets and runs Playwright, so it may take more than ExUnit's 60 s.
  @moduletag {:timeout, :timer.minutes(5)}

  @title "One source of truth"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)

    # The roadmap milestone is another milestone, with no Card.
    saved = Application.get_env(:conductor, :roadmap)

    Application.put_env(:conductor, :roadmap,
      repo: "conductor",
      milestone: "Roadmap",
      branch: "roadmap-graph",
      path: "ROADMAP-GRAPH.md"
    )

    on_exit(fn -> Application.put_env(:conductor, :roadmap, saved) end)
    Twin.add_milestone("conductor", "Roadmap")
    :ok
  end

  # Scenario: One repo still holds the milestone open

  defgiven ~r/^the milestone "(?<title>[^"]+)" is closed in conductor and open in guides\z/,
           %{title: @title},
           _ do
    cards = cards(["conductor", "guides"])
    Twin.close_milestone("conductor", @title)
    {:ok, %{cards: cards}}
  end

  defgiven ~r/^each of its Cards is closed\z/, _, %{cards: cards} do
    Enum.each(cards, &Twin.close/1)
    :ok
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, _ do
    :ok = GitHostSensor.read_dependencies()
    {:ok, view, _html} = live(build_conn(), "/progress")
    _html = loaded(view)
    {:ok, %{row: row(view)}}
  end

  defthen ~r/^the row of the milestone says "(?<words>[^"]+)"\z/, %{words: words}, %{row: row} do
    assert row |> LazyHTML.query("[data-still-open]") |> text() == words
    :ok
  end

  defthen ~r/^"guides" links to the milestone in guides\z/, _, %{row: row} do
    link = LazyHTML.query(row, "[data-still-open] a")
    assert text(link) == "guides"
    assert LazyHTML.attribute(link, "href") == [url("guides")]
    :ok
  end

  # Scenario: The milestone still has an open Card

  defgiven ~r/^the milestone "(?<title>[^"]+)" is open in conductor and in guides\z/,
           %{title: @title},
           _ do
    {:ok, %{cards: cards(["conductor", "guides"])}}
  end

  defgiven ~r/^one of its Cards is open\z/, _, %{cards: [_open | closed]} do
    Enum.each(closed, &Twin.close/1)
    :ok
  end

  defthen ~r/^the row of the milestone names no repo\z/, _, %{row: row} do
    assert row |> LazyHTML.query("[data-count]") |> text() == "1/2"
    assert row |> LazyHTML.query("[data-still-open]") |> Enum.empty?()
    :ok
  end

  # Success Criteria, User-facing: the page does not scroll sideways at 390 px. The head of a drawer takes each press,
  # so the test also proves that a press on the link opens the milestone and not the drawer.
  @tag :e2e
  test "a press on a repo of the row opens its milestone, and the page does not scroll sideways" do
    repos = ["conductor", "guides", "a-repo-with-a-name-that-is-longer-than-most", "dashboard"]
    repos |> cards() |> Enum.each(&Twin.close/1)
    :ok = GitHostSensor.read_dependencies()

    MenuBrowser.run(
      "still_open.spec.mjs",
      MenuBrowser.serve(),
      "a press on a repo opens its milestone",
      ["still-open-1440", "still-open-390"],
      [{"STILL_OPEN_URL", url("guides")}]
    )
  end

  # One open Card in the milestone @title of each of `repos`.
  defp cards(repos) do
    for repo <- repos do
      card = Twin.add_card(repo)
      Twin.put_milestone(card, @title)
      card
    end
  end

  # The address of the milestone @title of `repo`, as the GitHost Adapter gives it.
  defp url(repo) do
    {:ok, %{url: url}} = Gitea.milestone(repo, @title)
    assert url =~ "/#{repo}/milestone/"
    url
  end

  # The head of the drawer of @title in the Milestones panel.
  defp row(view) do
    [row] =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#milestones summary")
      |> Enum.filter(&(&1 |> LazyHTML.query("[data-name]") |> text() == @title))

    row
  end

  defp text(node), do: node |> LazyHTML.text() |> String.split() |> Enum.join(" ")
end
