defmodule Conductor.Features.Conductor329Test do
  # dendral/conductor#329: Conductor types the TechLead's to-do list as one prompt of several lines: a header with the
  # fingerprint and the time, then each item numbered, its Card, its Cause and its time left on one line and its text
  # below, with a blank line between items. The hooks of the TechLead's session still read the fingerprint of the list.
  #
  # The steps run as the tests of conductor#275 do: the test GitHost (test/support/adapters/git_host/fake.ex), the
  # test Engineer as each Engineer's session and as the TechLead's session (test/support/fake_ai_session.ex), and one
  # Poller pass at a fixed time, then each Command that it picked.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test turns the TechLead on in the app's config, and restarts the StateKeeper, a named process.
  use Cabbage.Feature, async: false, file: "conductor-329.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper

  # Mon 2026-12-07, 6:20 PM EST: the Engineer of conductor#322 ends its turn while CI runs.
  @t0 ~U[2026-12-07 23:20:00Z]

  @fingerprint ~r/v1:[0-9a-f]{64}/

  @ci_card "conductor#322"
  @error_card "Dendral-Platform#716"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _board} = BoardActions.start_board()
    Fake.add_card(@ci_card)
    Fake.add_card(@error_card)

    # The test config starts no TechLead; this test turns it on, as a workstation with no TECH_LEAD has it.
    old = Application.get_env(:conductor, :tech_lead)
    Application.put_env(:conductor, :tech_lead, true)
    on_exit(fn -> Application.put_env(:conductor, :tech_lead, old) end)

    # Each scenario starts with a new StateKeeper, as after a start of Conductor: it has typed no list yet.
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

    FakeAISession.start(:tech_lead, "the first prompt of the TechLead")
    :ok
  end

  # Scenario: A list of two items

  defgiven ~r/^one Stop of conductor#322 on ci-running with 25 min left, which Conductor does not type alone\z/,
           _,
           _ do
    ci_running()
    :ok
  end

  defgiven ~r/^one new Stop of Dendral-Platform#716 on conductor-error with 30 min left\z/,
           _,
           _ do
    conductor_error()
    :ok
  end

  defwhen ~r/^Conductor types the to-do list into the TechLead's session\z/, _, _ do
    # 5 minutes after the start of the ci-running Stop: 25 of its 30 minutes are left.
    pass(later(@t0, 5 * 60))
    assert [list] = typed()
    {:ok, %{list: list}}
  end

  defthen ~r/^the session gets one prompt with the lines "TODO LIST", the fingerprint, the time and "2 items."\z/,
          _,
          %{list: list} do
    assert ["TODO LIST", fingerprint, "2026-12-07 6:25 PM EST", "", "2 items.", "" | _rest] =
             String.split(list, "\n")

    assert fingerprint =~ ~r/\Av1:[0-9a-f]{64}\z/
  end

  defthen ~r/^item "1." starts with "NEW conductor#322 waiting on CI \(ci-running\), 25 min left:" and its text is on the next line\z/,
          _,
          %{list: list} do
    assert [heading, text] = item(list, 1)
    # The link of the Card's page follows the Card (conductor#505): the test GitHost gives it.
    assert heading ==
             "1. NEW conductor#322 (#{Fake.card_link("conductor#322")}) waiting on CI (ci-running), 25 min left:"

    assert text != ""
  end

  defthen ~r/^item "2." starts with "NEW Dendral-Platform#716"\z/, _, %{list: list} do
    assert [heading | text] = item(list, 2)

    assert String.starts_with?(
             heading,
             "2. NEW Dendral-Platform#716 (#{Fake.card_link("Dendral-Platform#716")}) Conductor error " <>
               "(conductor-error), 30 min left:"
           )

    assert Enum.join(text, "\n") =~ "failed after 1 try"
  end

  defthen ~r/^a blank line comes between the items\z/, _, %{list: list} do
    assert [_header, _count, first, second, _closing] = String.split(list, "\n\n")
    assert first =~ ~r/\A1\. /
    assert second =~ ~r/\A2\. /
  end

  defthen ~r/^the prompt ends with "Each item waits on you, and NEW marks an item that you did not read yet."\z/,
          _,
          %{list: list} do
    closing = list |> String.split("\n\n") |> List.last()

    assert String.starts_with?(
             closing,
             "Each item waits on you, and NEW marks an item that you did not read yet."
           )
  end

  # Scenario: Conductor still reads the fingerprint of a list

  defgiven ~r/^the TechLead's session got a list in the new form\z/, _, _ do
    ci_running()
    conductor_error()
    pass(later(@t0, 5 * 60))
    assert [list] = typed()
    assert list =~ "\n\n1. "
    [fingerprint] = Regex.run(@fingerprint, list)
    {:ok, %{list: list, fingerprint: fingerprint}}
  end

  defwhen ~r/^the hook reads the prompt\z/, _, %{list: list} do
    tech_lead_line("UserPromptSubmit", later(@t0, 6 * 60), list)
    pass(later(@t0, 6 * 60))
    tech_lead_line("Stop", later(@t0, 7 * 60))
    pass(later(@t0, 7 * 60 + 10))
    :ok
  end

  defthen ~r/^Conductor reads the fingerprint of that list\z/, _, %{fingerprint: fingerprint} do
    {:ok, actions} = StateKeeper.actions_of("tech-lead")
    reads = for action <- actions, action.command == "read_to_do", do: action.result
    assert Enum.any?(reads, &(&1 =~ fingerprint))
  end

  # The TechLead is between turns. conductor#322 waits on CI from t0: a quiet item, so Conductor types no list for it
  # alone (conductor#446).
  defp ci_running do
    tech_lead_line("Stop", later(@t0, -600))
    drag_into_build(@ci_card)
    Fake.open_pull_request(@ci_card, "commit-1")
    Fake.set_ci(@ci_card, "pending")
    reconcile()
    HookPass.send(@ci_card, "Stop", @t0, %{"last_assistant_message" => "Pushed. CI runs."})
    pass(later(@t0, 10))
    assert typed() == []
  end

  # A Command of Dendral-Platform#716 fails once, and Oban runs it again later: its conductor-error Stop starts at the
  # next pass.
  defp conductor_error do
    drag_into_build(@error_card)
    Fake.fail_comment_once(@error_card, :gitea_down)

    EventBus.hand(
      %{command: :report_change, card: @error_card, fingerprint: "329", text: "A change."},
      %{role: :owner}
    )

    Oban.drain_queue(queue: :default)
  end

  # The lines of item `number` of `list`: its heading, then its text.
  defp item(list, number) do
    list
    |> String.split("\n\n")
    |> Enum.find(&String.starts_with?(&1, "#{number}. "))
    |> String.split("\n")
  end

  defp tech_lead_line("UserPromptSubmit", at, prompt),
    do: HookPass.send(:tech_lead, "UserPromptSubmit", at, %{"prompt" => prompt})

  defp tech_lead_line("Stop", at),
    do: HookPass.send(:tech_lead, "Stop", at, %{"last_assistant_message" => "Done."})

  # Each text that Conductor typed into the TechLead's session, in order.
  defp typed, do: for({:tech_lead, text} <- FakeAISession.notices(), do: text)

  # One Poller pass at `now`, then each Command it picked.
  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defp later(time, seconds), do: DateTime.add(time, seconds)
end
