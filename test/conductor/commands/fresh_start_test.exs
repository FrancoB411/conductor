defmodule Conductor.Commands.FreshStartTest do
  @moduledoc "FreshStart gives a running Engineer a Fresh Start through the AI Session Adapter (lib/conductor/commands/fresh_start.ex)."

  # Not async: the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.FreshStart
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Scope
  alias Conductor.Test.CardText

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    start_supervised!(FakeAISession)
    Fake.add_card("conductor#7")

    # The StateKeeper keeps the state of each session for all the tests (conductor#121): the end of the Card's last
    # session clears it.
    :ok =
      Conductor.Runtime.StateKeeper.update(%Conductor.Core.Facts.SessionEnd{
        card: "conductor#7",
        exit_code: 0,
        started_at: 1,
        ended_at: 2,
        tokens: nil
      })
  end

  test "gives the running Engineer of the Card a Fresh Start" do
    FakeAISession.start("conductor#7", "The first prompt.")
    turn("conductor#7", "Stop")

    assert FreshStart.run(Scope.system(), %{card: "conductor#7"}) == :ok
    assert FakeAISession.fresh_starts() == ["conductor#7"]
    assert FakeAISession.starts() == ["conductor#7"]
  end

  test "the Fresh Start of red CI gives the first prompt, then the prompt of red CI that names ci_log (conductor#274)" do
    FakeAISession.start("conductor#7", "The first prompt.")
    turn("conductor#7", "Stop")

    params = %{card: "conductor#7", fingerprint: "conductor#7:fresh-start:c0ffee2"}
    assert FreshStart.run(Scope.system(), params) == :ok
    assert [{"conductor#7", prompt}] = FakeAISession.fresh_start_prompts()
    assert [first, red] = String.split(prompt, "\n\nCI ended red on commit ")
    assert first =~ "read AGENTS.md"
    assert red =~ ~r/\Ac0ffee2 /
    assert red =~ "call the tool ci_log with conductor#7"
  end

  test "the first prompt lists the Enforced Rules of the job's Card text and holds its Epic (conductor#526)" do
    FakeAISession.start("conductor#7", "The first prompt.")
    turn("conductor#7", "Stop")

    params = %{
      card: "conductor#7",
      fingerprint: "conductor#7:fresh-start:c0ffee2",
      card_text: CardText.valid(put: %{"Enforced Rules" => "- A rule: `test/a_test.exs`."}),
      epic: "conductor#m3",
      feature: "Feature: F\n"
    }

    assert FreshStart.run(Scope.system(), params) == :ok
    assert [{"conductor#7", prompt}] = FakeAISession.fresh_start_prompts()
    assert prompt =~ "- [ ] A rule: `test/a_test.exs`."
    assert prompt =~ "Epic conductor#m3"
  end

  # guides/architecture/boundary.md, rule 4 (conductor#526): only a Sensor reads the OutsideWorld. The fake GitHost
  # holds a newer Card text, a milestone of an Epic and a red pull request, so a read of any would change the prompt.
  test "reads no Card, no milestone and no status from the GitHost" do
    Fake.write_card("conductor#7", CardText.valid(put: %{"Enforced Rules" => "- A newer rule."}))
    Fake.add_milestone("conductor", 3, "```gherkin\nFeature: Newer\n```\n", ["conductor#7"])
    Fake.open_pull_request("conductor#7", "c0ffee2")
    Fake.ci_failed("conductor#7")
    FakeAISession.start("conductor#7", "The first prompt.")
    turn("conductor#7", "Stop")

    params = %{
      card: "conductor#7",
      fingerprint: "conductor#7:fresh-start:c0ffee2",
      card_text: CardText.valid(),
      epic: nil,
      feature: nil
    }

    assert FreshStart.run(Scope.system(), params) == :ok
    assert [{"conductor#7", prompt}] = FakeAISession.fresh_start_prompts()
    refute prompt =~ "A newer rule."
    refute prompt =~ "Epic"
    refute prompt =~ "The failed checks"
    assert Fake.reads(:card) == 0
    assert Fake.reads(:milestone) == 0
  end

  test "waits while the Engineer works on a turn, and types nothing (conductor#274)" do
    FakeAISession.start("conductor#7", "The first prompt.")
    turn("conductor#7", "UserPromptSubmit")

    assert FreshStart.run(Scope.system(), %{card: "conductor#7"}) == {:snooze, 30}
    assert FakeAISession.fresh_starts() == []
  end

  test "fails with no Engineer running on the Card, so ObanUniqueJob tries it again" do
    assert FreshStart.run(Scope.system(), %{card: "conductor#7"}) == {:error, :not_running}
    assert FakeAISession.fresh_starts() == []
  end

  test "an Engineer's Scope may not give an Engineer a Fresh Start" do
    FakeAISession.start("conductor#7", "The first prompt.")
    engineer = %Scope{account: "engineer-1", role: :engineer}

    assert FreshStart.run(engineer, %{card: "conductor#7"}) == {:error, :unauthorized}
    assert FakeAISession.fresh_starts() == []
  end

  # The Engineer's hook `hook` reaches the API, as Claude Code's hooks do (conductor#121).
  defp turn(card, hook),
    do: HookPass.send(card, hook, DateTime.utc_now(), %{})
end
