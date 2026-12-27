defmodule Conductor.Features.Conductor596Test do
  # dendral/conductor#596: Conductor counts the rule breaks per 100 sentences that the TechLead and the Engineers write
  # in their replies, Cards and comments. The steps write the Cards and the comments on the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex), and the replies in the test Engineer. The real Gitea Adapter and the
  # real Measures Sensor read them at a fixed time.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-596.feature"

  import ConductorWeb.DisplayLoads, only: [loaded: 1]
  import Phoenix.ConnTest, only: [build_conn: 0, get: 2]
  import Phoenix.LiveViewTest

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.API.Queries.Performance
  alias Conductor.Inputs.MeasuresPass

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-07 in the Owner's time zone, America/New_York: 9:00 AM, when the sessions write, and 10:05 AM, when the
  # Owner opens the page.
  @written ~U[2026-12-07 14:00:00Z]
  @now ~U[2026-12-07 15:05:00Z]

  @tech_lead "<!-- from=tech-lead -->\n"
  @engineer "\n\n<!-- from=engineer -->"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    %{conn: build_conn()}
  end

  # Scenario: The Owner sees today's rule breaks

  # The step below writes the texts, as it knows which sentences break a rule.
  defgiven ~r/^the TechLead and the Engineers wrote 200 sentences today\z/, _, _ do
    {:ok, %{sentences: 200}}
  end

  # Each of the four kinds of text has 50 sentences. Four sentences are too long, and two name a Card with no title.
  defgiven ~r/^6 of those sentences break a rule of the communication guide\z/,
           _,
           %{sentences: 200} do
    card = Twin.file_card("conductor", @tech_lead <> prose([long()], 50), @written)
    Twin.comment(card, @tech_lead <> prose([long(), "Card 7 is next."], 50), "bot", @written)

    # The comment of an Engineer in another repo of the org.
    other = Twin.add_card("guides")
    Twin.comment(other, prose([long()], 50) <> @engineer, "bot", @written)
    FakeAISession.reply(prose([long(), "Card 8 waits."], 50), @written)

    # Conductor counts the texts of two days ago in no hour of the window.
    old = DateTime.add(@written, -2 * 86_400)
    Twin.file_card("conductor", @tech_lead <> prose([long()], 1), old)
    Twin.comment(card, prose([long()], 1) <> @engineer, "bot", old)
    FakeAISession.reply(long(), old)
    :ok
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, %{conn: conn} do
    MeasuresPass.run(@now)
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    {:ok, %{view: view}}
  end

  defthen ~r/^"Rule breaks per 100 sentences" shows 3\z/, _, %{view: view} do
    measure = "#performance-reliability #measure-rule_breaks_per_100"
    assert has_element?(view, measure, "Rule breaks per 100 sentences")
    assert value(view) =~ ~r/\A\s*3\s*\z/
    assert has_element?(view, "#{measure}[data-state=warning]")
    assert has_element?(view, measure, "3 per 100 sentences in 24 h · goal under 2")
    assert measured() == 3.0
    :ok
  end

  # Scenario: A scenario of a Card counts as prose

  defgiven ~r/^the Story of a Card holds a Then step of 30 words\z/, _, _ do
    story = """
    ### Story
    ```gherkin
    Scenario: One
      Given a Card
      When the Owner reads the Card
      Then #{words(29)}
    ```
    """

    Twin.file_card("conductor", @tech_lead <> story, @written)
    {:ok, %{sentences: 5}}
  end

  defwhen ~r/^the Measures Sensor reads the (Card|comment)\z/, _, _ do
    MeasuresPass.run(@now)
    :ok
  end

  # One break in the 5 lines of the Card: its heading, the name of the scenario and its three steps.
  defthen ~r/^Conductor counts one rule break for that step\z/, _, %{sentences: 5} do
    assert measured() == 20.0
    :ok
  end

  # Scenario: Code is no prose

  defgiven ~r/^a comment holds a shell block with a line of 40 words\z/, _, _ do
    text = "Run this:\n```sh\n#{words(40)}\n```" <> @engineer
    Twin.comment(Twin.add_card(), text, "bot", @written)
    :ok
  end

  defthen ~r/^Conductor counts no rule break for that line\z/, _, _ do
    assert measured() == 0.0
    :ok
  end

  # Scenario: Conductor's own comments do not count

  # A review with the mark of an Engineer in its text is still a comment of Conductor.
  defgiven ~r/^Conductor wrote a code review comment today\z/, _, _ do
    review =
      "Conductor's code review: Fail. #{long()} The mark `<!-- from=engineer -->` is missing.\n\n" <>
        "<!-- code-review commit=c0ffee1 inputs=v1:x round=1 blocking= verdict=fail -->"

    card = Twin.add_card()
    Twin.comment(card, review, "bot", @written)
    Twin.comment(card, "<!-- from=conductor -->\nConductor: #{long()}", "bot", @written)
    :ok
  end

  defthen ~r/^Conductor counts none of its sentences\z/, _, _ do
    assert measured() == :not_measured
    :ok
  end

  # Scenario: A day with no text is not measured

  defgiven ~r/^nobody wrote a reply, a Card or a comment today\z/, _, _ do
    assert GitHost.texts(DateTime.add(@now, -86_400), @now) == {:ok, []}
    assert FakeAISession.replies(0) == {:ok, []}
    :ok
  end

  defthen ~r/^"Rule breaks per 100 sentences" shows "not measured"\z/, _, %{view: view} do
    assert value(view) =~ "not measured"
    assert measured() == :not_measured
    :ok
  end

  # `count` sentences: `breaks`, and a short sentence for each other one.
  defp prose(breaks, count),
    do: Enum.join(breaks ++ List.duplicate("The scan is done.", count - length(breaks)), " ")

  # A sentence of 26 words, one more than the limit of the guide.
  defp long, do: String.capitalize(words(26)) <> "."

  defp words(count), do: Enum.map_join(1..count, " ", &"word#{&1}")

  defp value(view), do: view |> element("#measure-rule_breaks_per_100-value") |> text()

  defp text(element), do: element |> render() |> LazyHTML.from_fragment() |> LazyHTML.text()

  # The measure at the newest hour, from the page's one Query.
  defp measured do
    {:ok, %{hours: hours}} = Performance.today(Conductor.Scope.for_account("owner", :owner))
    Enum.find(List.last(hours).measures, &(&1.name == "rule_breaks_per_100")).value
  end
end
