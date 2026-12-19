defmodule Conductor.Features.Conductor526Test do
  # dendral/conductor#526: the CommandPicker gives each Command the Card text and the Epic from the Facts, so no
  # Command reads the Card, the milestone or the failed checks from Gitea again. The steps drive the real Gitea Adapter
  # through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), the test Engineer
  # (test/support/fake_ai_session.ex) and the test Reviewer (test/support/fake_reviewer.ex). Each step that runs a
  # Command first lets the GitHost Sensor read the Card, then changes the Card text and the Feature on the twin, and
  # only then runs the Command: a Command that read Gitea again would see the new text.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-526.feature"

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
  alias Conductor.Test.CardText

  # The rule of the Card text that the GitHost Sensor read, and the rule of the newer text that it did not read.
  @read_rule "Each report names its Card: `test/report_test.exs`."
  @newer_rule "Each report names its Epic: `test/epic_report_test.exs`."

  @feature """
  Feature: Reports name their Card
    As the Owner
    So that I find the Card of each report
    I want each report to name its Card

    Scenario: A report names its Card
      Given a report of conductor#7
      When the Owner opens it
      Then it names conductor#7
  """

  @newer_feature String.replace(@feature, "names its Card", "names its Epic")

  @diff """
  diff --git a/lib/report.ex b/lib/report.ex
  --- a/lib/report.ex
  +++ b/lib/report.ex
  @@ -1,2 +1,3 @@
   defmodule Report do
  +  def lines(card), do: [card]
   end
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    {:ok, %{repo: "conductor-#{System.unique_integer([:positive])}"}}
  end

  # Scenario: Conductor starts an Engineer

  defgiven ~r/^a Card in Build of an Epic, whose Card and Epic Facts the GitHost Sensor read\z/,
           _,
           %{repo: repo} do
    title = "Reports"
    Twin.add_milestone(repo, title)
    Twin.describe_milestone(repo, title, "Reports.\n\n```gherkin\n" <> @feature <> "```\n")

    card = Twin.add_card(repo)
    Twin.write_card(card, text(@read_rule))
    Twin.put_milestone(card, title)
    Twin.move(card, "Build")

    # Two reads, with no Command run: the first walk gives Build, and the second Build order picks the start.
    read(card)
    read(card)
    assert FakeAISession.starts() == []

    # Gitea changes after the read: a Command that read Gitea again would see the newer text.
    Twin.write_card(card, text(@newer_rule))
    Twin.describe_milestone(repo, title, "Reports.\n\n```gherkin\n" <> @newer_feature <> "```\n")
    {:ok, %{card: card, epic: repo <> "#m" <> Integer.to_string(Twin.milestone_id(repo, title))}}
  end

  defwhen ~r/^ObanUniqueJob runs StartEngineer\z/, _, %{card: card} do
    run_commands()
    assert FakeAISession.starts() == [card]
    :ok
  end

  defthen ~r/^the first prompt lists the Enforced Rules and the Epic's Feature of the Facts, and the Command reads no Card and no milestone from Gitea\z/,
          _,
          %{card: card, epic: epic} do
    assert [{^card, prompt}] = FakeAISession.first_prompts()
    assert prompt =~ "- [ ] " <> @read_rule
    assert prompt =~ "Epic " <> epic
    assert prompt =~ @feature
    refute prompt =~ @newer_rule
    refute prompt =~ "names its Epic"
    :ok
  end

  # Scenario: CI ends red on a commit

  defgiven ~r/^an Engineer whose pull request has a red commit\z/, _, %{repo: repo} do
    card = Twin.add_card(repo)
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)
    tick(card)
    assert FakeAISession.starts() == [card]

    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "failure")
    read(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^ObanUniqueJob runs TellEngineer\z/, _, %{card: card} do
    run_commands()
    assert FakeAISession.prompts() == [{card, "c0ffee1"}]
    :ok
  end

  defthen ~r/^the prompt names the red commit and the tool ci_log, and the Command reads no status from Gitea\z/,
          _,
          %{card: card} do
    assert [prompt] = for({:tell, ^card, prompt} <- FakeAISession.calls(), do: prompt)
    assert prompt =~ "CI ended red on commit c0ffee1"
    assert prompt =~ "call the tool ci_log with #{card}"
    refute prompt =~ "The failed checks"

    # No GitHost function reads the failed checks of a commit any more: the CILog Sensor reads their logs.
    refute function_exported?(GitHost, :failed_checks, 2)
    refute function_exported?(Gitea, :failed_checks, 2)
    :ok
  end

  # Scenario: Conductor reviews a commit

  defgiven ~r/^a Card in Review\z/, _, %{repo: repo} do
    card = Twin.add_card(repo)
    Twin.write_card(card, text(@read_rule))
    Twin.move(card, "Build")
    tick(card)
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "success")
    read(card)
    assert FakeReviewer.calls(card) == []

    # Gitea changes after the read: a review that read the Card again would see the newer text.
    Twin.write_card(card, text(@newer_rule))
    {:ok, %{card: card}}
  end

  defwhen ~r/^ObanUniqueJob runs ReviewCode\z/, _, %{card: card} do
    run_commands()
    assert [_review] = FakeReviewer.calls(card)
    :ok
  end

  defthen ~r/^the review reads the Card text of the job, not a new read of the Card\z/,
          _,
          %{card: card} do
    assert [{prompt, _ask}] = FakeReviewer.calls(card)
    assert prompt =~ @read_rule
    refute prompt =~ @newer_rule
    :ok
  end

  # A Card text that passes SpecValid, with one line `rule` under its Enforced Rules.
  defp text(rule), do: CardText.valid(put: %{"Enforced Rules" => "- " <> rule})

  # The Board Sensor and the GitHost Sensor read the Card, and no Command runs.
  defp read(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    read(card)
    run_commands()
  end

  defp run_commands, do: Oban.drain_queue(queue: :default)
end
