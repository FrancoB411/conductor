defmodule Conductor.Core.EpicTest do
  @moduledoc """
  An Epic's Feature, its Epic test, the Check `EpicTestMatchesFeature`, the `EpicMet` Event and the CommandPicker's
  picks of them (dendral/conductor#201, dendral/conductor#425; lib/conductor/core/epic.ex). Unit level: pure functions
  only.
  """

  use ExUnit.Case, async: true

  doctest Conductor.Core.Epic

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Epic
  alias Conductor.Core.Events
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.EpicMet
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Epic, as: EpicFact
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.EpicTestMatchesFeature
  alias Conductor.Core.Lifecycle.Checks.SpecValid
  alias Conductor.Runtime.CommandModules
  alias Conductor.Test.CardText

  @feature """
  Feature: The report lists the Cards
    As the Owner
    So that I see each Card
    I want a report

    Scenario: The report lists a Card
      Given a Card
      When the report runs
      Then it lists the Card
  """

  defp scenarios(feature) do
    {scenarios, []} = Epic.feature("conductor#m3", feature)
    scenarios
  end

  describe "the Feature of an Epic" do
    test "is the gherkin block of the milestone's description, read as its Scenarios with their steps" do
      gherkin = Epic.feature_text("The report.\n\n```gherkin\n" <> @feature <> "```\n")

      assert {[%{name: "Scenario: The report lists a Card", steps: steps}], []} =
               Epic.feature("conductor#m3", gherkin)

      assert steps == ["Given a Card", "When the report runs", "Then it lists the Card"]
    end

    test "a milestone with no gherkin block is a plain milestone, with no Feature" do
      assert Epic.feature_text("The Cards of the Known breaks list.") == nil
    end

    test "a malformed Feature gives a problem that names the Epic" do
      assert {nil, [~s(the Feature of the Epic conductor#m3: Scenario "S" has no Then step)]} =
               Epic.feature(
                 "conductor#m3",
                 "Feature: F\n  Scenario: S\n    Given a\n    When b\n"
               )

      assert {nil, ["the Feature of the Epic conductor#m3 has no Scenario"]} =
               Epic.feature("conductor#m3", "Feature: F\n  As the Owner\n")
    end

    test "the Feature's own lines, spaces, comments and tags do not change the Scenarios" do
      other =
        String.replace(@feature, "As the Owner", "As the TechLead") <> "\n  # a comment\n"

      tagged = String.replace(other, "  Scenario:", "  @slow\n  Scenario:")
      assert scenarios(tagged) == scenarios(@feature)

      refute scenarios(String.replace(@feature, "When the report runs", "When it runs")) ==
               scenarios(@feature)
    end
  end

  describe "syntactic validation of a Card of an Epic" do
    test "a malformed Feature fails each Card of the Epic by the rule of a Card's Story" do
      {nil, problems} = Epic.feature("conductor#m3", "Feature: F\n  Scenario: S\n    Given a\n")
      assert problems != []

      for card <- ["conductor#7", "conductor#8"] do
        facts =
          %{}
          |> Facts.put(%Card{card: card, body: CardText.valid()})
          |> Facts.put(%EpicFact{
            card: card,
            epic: "conductor#m3",
            open?: true,
            problems: problems
          })

        assert SpecValid.check(facts) == :fail
      end
    end

    test "a malformed Feature puts its problem in the Card's :spec Fact, so SpecValid gives Fail" do
      card = %Card{card: "conductor#7", body: CardText.valid()}
      {nil, problems} = Epic.feature("conductor#m3", "Feature: F\n  As the Owner\n")

      epic = %EpicFact{
        card: "conductor#7",
        epic: "conductor#m3",
        open?: true,
        problems: problems
      }

      facts = %{} |> Facts.put(card) |> Facts.put(epic)
      assert facts.spec == problems
      assert SpecValid.check(facts) == :fail

      # The Card Fact after the Epic Fact keeps the Epic's problems.
      assert (facts |> Facts.put(card)).spec == problems

      # An Epic Fact before any Card Fact puts no :spec: the Card Fact computes it.
      refute Map.has_key?(Facts.put(%{}, epic), :spec)

      # A Card that is in no Epic any more loses the key and the problem.
      facts = Facts.put(facts, %EpicFact{card: "conductor#7"})
      refute Map.has_key?(facts, :epic)
      assert facts.spec == []
    end
  end

  describe "EpicTestMatchesFeature" do
    # The notices of a stale Epic test that the walk of `facts` picks, from the Card's own Event.
    defp notices(facts) do
      {walk, _results} = Lifecycle.walk("conductor#7", facts, %{})

      for %CardChanged{} = event <- Events.of_update("conductor#7", %{}, facts, nil, walk),
          %{command: :notify_engineer} = command <- CommandPicker.pick(event),
          do: command
    end

    defp facts(test, opts \\ []) do
      %{
        epic: %EpicFact{
          card: "conductor#7",
          epic: "conductor#m3",
          open?: Keyword.get(opts, :open?, true),
          scenarios: scenarios(@feature),
          test: test
        },
        pull_request: %PullRequest{
          card: "conductor#7",
          number: 1,
          head: "c0ffee1",
          merged: false,
          ci_commit: "c0ffee1"
        }
      }
    end

    test "passes when the Epic test on the newest commit holds the Scenarios, also with a :gap tag" do
      assert EpicTestMatchesFeature.check(facts(Epic.test("c0ffee1", @feature, "@tag :gap"))) ==
               :pass
    end

    test "gives Fail when the Epic test is missing, stale or of an older commit" do
      assert EpicTestMatchesFeature.check(facts(nil)) == :fail
      assert EpicTestMatchesFeature.check(facts(Epic.test("c0ffee1", "", ""))) == :fail

      stale = String.replace(@feature, "Then it lists the Card", "Then it lists it")
      assert EpicTestMatchesFeature.check(facts(Epic.test("c0ffee1", stale, ""))) == :fail
      assert EpicTestMatchesFeature.check(facts(Epic.test("c0ffee0", @feature, ""))) == :fail
    end

    test "passes for a Card of no Epic, of a closed Epic, and for a merged pull request" do
      assert EpicTestMatchesFeature.check(%{pull_request: %PullRequest{card: "c#1"}}) == :pass
      assert EpicTestMatchesFeature.check(facts(nil, open?: false)) == :pass

      assert EpicTestMatchesFeature.check(put_in(facts(nil).pull_request.merged, true)) == :pass
    end

    test "its fix tells the Engineer once for each Feature and Epic test, and waits for the newest commit" do
      stale = Epic.test("c0ffee1", String.replace(@feature, "a Card\n", "two Cards\n"), "")
      card = %Card{card: "conductor#7", body: CardText.valid()}
      base = facts(stale) |> Map.put(:card, card) |> Map.put(:spec, []) |> moved()

      {walk, _results} = Lifecycle.walk("conductor#7", base, %{})
      assert %{stage: :build, fix: :notify_engineer, fingerprint: "v1:" <> _} = walk

      # The notice names the hash of the Scenarios of the Feature and of the Epic test, and ObanUniqueJob keys it by its
      # params (conductor#574). A new commit with the same Epic test keeps the key.
      assert [%{input: "epic_test", scenarios: "v1:" <> _} = notice] = notices(base)

      pushed =
        base
        |> put_in([:epic, Access.key(:test)], %{stale | commit: "c0ffee2"})
        |> put_in([:pull_request, Access.key(:head)], "c0ffee2")
        |> put_in([:pull_request, Access.key(:ci_commit)], "c0ffee2")

      assert [same] = notices(pushed)
      assert key(same) == key(notice)

      # An Epic test of an older commit gives no fix until the Sensor reads the newest.
      behind =
        base
        |> put_in([:pull_request, Access.key(:head)], "c0ffee3")
        |> put_in([:pull_request, Access.key(:ci_commit)], "c0ffee3")

      assert {%{fix: :notify_engineer, fingerprint: nil}, _} =
               Lifecycle.walk("conductor#7", behind, %{})

      assert notices(behind) == []

      # A Card of the Epic with no Epic test yet gives no fix either, until the Sensor reads one.
      untested = put_in(base, [:epic, Access.key(:test)], nil)

      assert {%{fix: :notify_engineer, fingerprint: nil}, _} =
               Lifecycle.walk("conductor#7", untested, %{})

      event = %CardChanged{
        card: "conductor#7",
        stage: :build,
        fix: :notify_engineer,
        fingerprint: walk.fingerprint
      }

      # From the second red commit the Fresh Start gives the first prompt, with the Feature, in place of the notice.
      red = %{event | failed_commits: ["c0ffee0", "c0ffee1"]}
      assert [%{command: :fresh_start}] = CommandPicker.pick(red)
    end

    # The Facts of a Card that the Owner moved into Build.
    defp moved(facts), do: facts |> Map.put(:column, "Build") |> Map.put(:approved, facts.card)
  end

  describe "the close of an Epic" do
    defp merged(test, opts \\ []) do
      %{
        epic: %EpicFact{
          card: "conductor#7",
          epic: "conductor#m3",
          open?: Keyword.get(opts, :open?, true),
          scenarios: scenarios(@feature),
          test: test
        },
        pull_request: %PullRequest{card: "conductor#7", head: "c0ffee1", merged: true}
      }
    end

    defp met(facts), do: EpicMet.of("conductor#7", {%{}, nil}, {facts, :done})

    test "the merge of a Card whose Epic test passes in full meets the open Epic" do
      assert [%EpicMet{card: "conductor#7", epic: "conductor#m3", head: "c0ffee1"} = event] =
               met(merged(Epic.test("c0ffee1", @feature, "")))

      assert [
               %{
                 command: :close_epic,
                 card: "conductor#7",
                 epic: "conductor#m3",
                 head: "c0ffee1",
                 fingerprint: "conductor#7:close-epic:conductor#m3"
               }
             ] = CommandPicker.close(event)
    end

    test "an Epic test with a :gap tag on the merged commit closes no Epic" do
      assert met(merged(Epic.test("c0ffee1", @feature, "  @tag :gap\n"))) == []
      assert met(merged(Epic.test("c0ffee1", @feature, "  @moduletag :gap\n"))) == []
    end

    test "a stale Epic test, a closed Epic, an end off the Board and a Card already Done close no Epic" do
      stale = String.replace(@feature, "a Card\n", "two Cards\n")
      assert met(merged(Epic.test("c0ffee1", stale, ""))) == []
      assert met(merged(Epic.test("c0ffee1", @feature, ""), open?: false)) == []

      facts = merged(Epic.test("c0ffee1", @feature, ""))
      assert EpicMet.of("conductor#7", {%{}, nil}, {facts, :off_board}) == []
      assert EpicMet.of("conductor#7", {facts, :done}, {facts, :done}) == []
    end

    test "the step into Done gives the WorkEnded Event and then the EpicMet Event" do
      facts = merged(Epic.test("c0ffee1", @feature, ""))

      assert [%{why: :done}, %EpicMet{}] =
               Events.of_ending(
                 "conductor#7",
                 {%{}, %{stage: :review}},
                 {facts, %{stage: :done}},
                 false
               )
    end

    test "the comment on the Card links the milestone, names the merged commit, and its marker shows the Epic closed" do
      milestone = %{
        title: "Owner-zone dates",
        url: "http://127.0.0.1:3000/dendral/conductor/milestone/3"
      }

      text = Epic.closed_text("conductor#m3", milestone, "c0ffee1")
      assert text =~ "[Owner-zone dates](http://127.0.0.1:3000/dendral/conductor/milestone/3)"
      assert text =~ "c0ffee1"
      assert Epic.closed?(["other", text])
      refute Epic.closed?(["other"])
    end
  end

  test "the Epic test lives in two files named after the milestone" do
    assert Epic.feature_path("app-template#m12") == "test/features/epic-app-template-m12.feature"
    assert Epic.runner_path("app-template#m12") == "test/features/epic_app_template_m12_test.exs"
  end

  # The key by which ObanUniqueJob keeps `command`: the hash of its name and of the params that its module declares as
  # its input (conductor#574).
  defp key(command), do: Fingerprinter.key(command, CommandModules.inputs(command.command))
end
