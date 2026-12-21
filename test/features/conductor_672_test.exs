defmodule Conductor.Features.Conductor672Test do
  # dendral/conductor#672: the Engineer limit bounds every start. The TechLead's restart_engineer of a Card with no
  # running Engineer gets 409 while the limit is full, and the reply names the Card's place in the Build queue: the
  # Build queue starts its Engineer in its turn (conductor#654). A restart of a running Engineer ends one session and
  # starts one, so it runs at a full limit too.
  # The scenarios run on the test GitHost (test/support/adapters/git_host/fake.ex) and the test Engineer
  # (test/support/fake_ai_session.ex): the Owner drags each Card into Build, and each pass runs one Poller pass, then
  # each Command it picked. The Owner saves the Engineer limit through the API, as the Controls page tells the Owner to.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-672.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]
  import Conductor.Test.APIRequests, only: [as: 3, save_settings: 2]
  import Phoenix.ConnTest
  import Plug.Conn, only: [put_req_header: 3]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.StopsPass
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-21, 1:05 AM EST: the TechLead restarts the dead Engineers after the reboot.
  @t0 ~U[2026-12-21 06:05:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, board} = BoardActions.start_board()
    Map.put(board, :conn, build_conn())
  end

  # Scenario: The limit is full / Scenario: The Engineer runs

  defgiven ~r/^the Engineer limit is 2 and two Engineers run\z/, _, %{conn: conn, card: card} do
    save_settings(conn, %{"max_running_cards" => 3})
    [b, c] = [new_card(), new_card()]
    Enum.each([b, c, card], &drag_into_build/1)
    Fake.set_order("Build", [b, c, card])
    pass(5)

    # The third Card's Engineer dies, and the Owner lowers the limit: two Engineers run, at the limit.
    :ok = FakeAISession.stop(card)
    save_settings(conn, %{"max_running_cards" => 2})
    pass(10)
    assert FakeAISession.running?(b) and FakeAISession.running?(c)
    {:ok, %{running: [b, c]}}
  end

  defgiven ~r/^the Engineer of a third Card in Build does not run\z/, _, %{card: card} do
    refute FakeAISession.running?(card)
    {:ok, %{starts: length(FakeAISession.starts())}}
  end

  defwhen ~r/^the TechLead sends restart_engineer for the third Card\z/, _, %{card: card} do
    {:ok, %{reply: restart(card)}}
  end

  defthen ~r/^Conductor starts no Engineer\z/, _, %{card: card, starts: starts, reply: reply} do
    assert reply.status == 409
    refute FakeAISession.running?(card)
    assert length(FakeAISession.starts()) == starts
    :ok
  end

  defthen ~r/^the reply says that the Card waits in the Build queue and names its place\z/,
          _,
          %{card: card, reply: reply} do
    assert json_response(reply, 409)["reason"] ==
             "the Engineer limit of 2 is full, and no Engineer of #{card} runs: #{card} waits in the Build " <>
               "queue at place 1, and Conductor starts its Engineer in its turn"

    :ok
  end

  # Scenario: A slot is free

  # The Owner lowers the limit to 1 before the second Card's Engineer starts, so it waits, then raises the limit to 2
  # with no pass after.
  defgiven ~r/^the Engineer limit is 2 and one Engineer runs\z/, _, %{conn: conn, card: card} do
    save_settings(conn, %{"max_running_cards" => 1})
    second = new_card()
    drag_into_build(card)
    drag_into_build(second)
    Fake.set_order("Build", [card, second])
    pass(5)
    save_settings(conn, %{"max_running_cards" => 2})
    assert FakeAISession.running?(card)
    {:ok, %{second: second}}
  end

  defgiven ~r/^the Engineer of a second Card in Build does not run\z/, _, %{second: second} do
    refute FakeAISession.running?(second)
    :ok
  end

  defwhen ~r/^the TechLead sends restart_engineer for the second Card\z/, _, %{second: second} do
    {:ok, %{reply: restart(second)}}
  end

  defthen ~r/^Conductor starts its Engineer\z/, _, %{second: second, reply: reply} do
    assert json_response(reply, 202)["kept"] == "restart_engineer"
    assert FakeAISession.running?(second)
    :ok
  end

  # Scenario: The Engineer runs

  defwhen ~r/^the TechLead sends restart_engineer for one of them\z/, _, %{running: [b, _c]} do
    {:ok, %{reply: restart(b)}}
  end

  defthen ~r/^Conductor restarts that Engineer\z/, _, %{running: [b, c], reply: reply} do
    assert json_response(reply, 202)["kept"] == "restart_engineer"
    assert b in FakeAISession.stops()
    assert FakeAISession.running?(b) and FakeAISession.running?(c)
    assert FakeAISession.starts() |> Enum.filter(&(&1 == b)) |> length() == 2
    :ok
  end

  defp new_card do
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    card
  end

  # The TechLead's restart_engineer through the real Endpoint, then each Command that ObanUniqueJob keeps runs.
  defp restart(card) do
    reply =
      build_conn()
      |> as(LinuxUserHeader.conductor(), Tokens.tech_lead())
      |> put_req_header("content-type", "application/json")
      |> post("/api/commands/restart_engineer", Jason.encode!(%{card: card}))

    Oban.drain_queue(queue: :default)
    reply
  end

  # One Poller pass, `seconds` after @t0: the Engineers Sensor and the Clock, then each Command it picked.
  defp pass(seconds) do
    StopsPass.run(DateTime.add(@t0, seconds))
    Oban.drain_queue(queue: :default)
    :ok
  end
end
