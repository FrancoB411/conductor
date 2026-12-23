defmodule Conductor.Inputs.API.BareNumberTest do
  # conductor#713: a line with a bare number, such as "build 712", reads the Draft column of the Board, and no other
  # line does. When the Board gives no answer, only a Card that the StateKeeper holds has a number. Each request
  # goes through the real Endpoint, as in the TechLead's chat. Not async: the StateKeeper and the test GitHost are
  # named processes.
  use ExUnit.Case, async: false
  use Mimic

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Conductor.Test.APIRequests, only: [card_in: 1, chat_line: 2, move_grants: 0]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Inputs.Sensors.DraftCards

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    {:ok, tech_lead: Conductor.Test.APIRequests.tech_lead_chat()}
  end

  test "Gitea answers with an error: a number that no held Card has grants nothing, and the answer says why",
       %{tech_lead: tech_lead} do
    Fake.fail_cards_in(:gitea_down)
    assert_board_not_read(tech_lead)
  end

  test "Gitea gives no answer at all: the read crashes alone, and the answer says why",
       %{tech_lead: tech_lead} do
    stub(Fake, :cards_in, fn "Draft" -> raise Req.TransportError, reason: :econnrefused end)
    assert capture_log(fn -> assert_board_not_read(tech_lead) end) =~ "connection refused"
  end

  test "a slow Gitea: the read stops at its time limit, and the answer says why",
       %{tech_lead: tech_lead} do
    saved = Application.fetch_env!(:conductor, DraftCards)
    Application.put_env(:conductor, DraftCards, timeout: 20)
    on_exit(fn -> Application.put_env(:conductor, DraftCards, saved) end)
    Fake.slow_cards_in(:timer.minutes(5))
    assert capture_log(fn -> assert_board_not_read(tech_lead) end) =~ "time limit of 20 ms"
  end

  test "an empty Draft column, and no held Card with the number: no grant, and the Board is not blamed",
       %{tech_lead: tech_lead} do
    number = new_number()
    reply = json_response(chat_line(tech_lead, "build #{number}"), 200)
    assert %{"granted" => nil, "reason" => reason} = reply
    assert reason =~ "#{number}"
    refute reason =~ "could not read the Board"
    assert move_grants() == []
  end

  test "the Board cannot be read: the number of a held Card still names it", %{
    tech_lead: tech_lead
  } do
    Fake.fail_cards_in(:gitea_down)
    card = card_in("Draft")
    [_repo, number] = String.split(card, "#")

    assert %{"granted" => [%{"card" => ^card}]} =
             json_response(chat_line(tech_lead, "build #{number}"), 201)
  end

  test "a held Card and a Draft Card of another repo with one number: no grant, and the answer names both",
       %{tech_lead: tech_lead} do
    held = card_in("Build")
    [_repo, number] = String.split(held, "#")
    Fake.add_card("harness##{number}")

    reply = json_response(chat_line(tech_lead, "build #{number}"), 200)
    assert %{"granted" => nil, "reason" => reason} = reply
    assert reason =~ held
    assert reason =~ "harness##{number}"
  end

  test "a Draft Card that the StateKeeper holds too counts once", %{tech_lead: tech_lead} do
    card = card_in("Draft")
    [_repo, number] = String.split(card, "#")
    Fake.add_card(card)

    assert %{"granted" => [%{"card" => ^card}]} =
             json_response(chat_line(tech_lead, "start #{number}"), 201)
  end

  test "a line with no bare number reads no column of the Board", %{tech_lead: tech_lead} do
    reject(&Fake.cards_in/1)

    for line <- [
          "build conductor##{new_number()}",
          "move conductor##{new_number()} into Build",
          "yes",
          "good morning",
          "build 446 failed again"
        ] do
      assert chat_line(tech_lead, line).status in [200, 201], line
    end
  end

  # "build <n>" of a number that no held Card has makes no grant, and the answer says that the Board could not be read.
  defp assert_board_not_read(tech_lead) do
    number = new_number()
    reply = json_response(chat_line(tech_lead, "build #{number}"), 200)
    assert %{"granted" => nil, "reason" => reason} = reply
    assert reason =~ "could not read the Board"
    assert reason =~ "build <repo>##{number}"
    assert move_grants() == []
  end

  # A number that no other test's Card has.
  defp new_number, do: 700_000 + System.unique_integer([:positive])
end
