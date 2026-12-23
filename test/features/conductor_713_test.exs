defmodule Conductor.Features.Conductor713Test do
  # dendral/conductor#713: "build <n>" names a Draft Card after a restart too. The StateKeeper holds no Card after a
  # start, so Conductor reads the Draft column of the Board when the Owner types a bare number.
  #
  # Each scenario drives the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex).
  # The Owner's line goes through the TechLead's UserPromptSubmit hook, as in the chat. The twin numbers the Cards of
  # each new test org from 1, so the number of the twin's Card stands in place of 712.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test restarts the StateKeeper, a named process, and names the Gitea module as the GitHost Adapter.
  use Cabbage.Feature, async: false, file: "conductor-713.feature"

  import Phoenix.ConnTest
  import Conductor.Test.APIRequests, only: [chat_line: 2, clock_fact: 0, move_grants: 0]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.APIRequests

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, %{tech_lead: APIRequests.tech_lead_chat()}}
  end

  setup do
    BoardActions.use_git_host(Gitea)
    Twin.new_org()
    :ok
  end

  defgiven ~r/^conductor#712 is in Draft on the Board\z/, _, _ do
    {:ok, %{cards: [draft("conductor")]}}
  end

  defgiven ~r/^conductor#712 and Dendral-Platform#712 are in Draft on the Board\z/, _, _ do
    cards = [draft("conductor"), draft("Dendral-Platform")]
    assert [_one_number] = cards |> Enum.map(&number/1) |> Enum.uniq()
    {:ok, %{cards: cards}}
  end

  defgiven ~r/^Conductor started again after (?:the Card was|both Cards were) filed\z/, _, _ do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    # The new StateKeeper reads the time from the next Clock Fact, as after a start.
    :ok = clock_fact()
    assert StateKeeper.cards() == []
    :ok
  end

  defwhen ~r/^the Owner types "build 712" in the TechLead chat\z/,
          _,
          %{cards: [card | _], tech_lead: tech_lead} do
    {:ok, %{reply: chat_line(tech_lead, "build #{number(card)}")}}
  end

  defthen ~r/^the TechLead has one grant to move conductor#712 into Build\z/,
          _,
          %{cards: [card], reply: reply} do
    assert %{"granted" => [%{"card" => ^card}]} = json_response(reply, 201)
    assert [%{card: ^card, count: 1}] = move_grants()
    :ok
  end

  defthen ~r/^the line makes no grant\z/, _, %{reply: reply} do
    assert %{"granted" => nil} = json_response(reply, 200)
    assert move_grants() == []
    :ok
  end

  defthen ~r/^the answer names both Cards\z/, _, %{cards: cards, reply: reply} do
    %{"reason" => reason} = json_response(reply, 200)
    for card <- cards, do: assert(reason =~ card)
    :ok
  end

  defp draft(repo) do
    card = Twin.add_card(repo)
    assert Twin.column(card) == "Draft"
    card
  end

  defp number(card), do: card |> String.split("#") |> List.last()
end
