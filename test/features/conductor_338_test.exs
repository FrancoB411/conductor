defmodule Conductor.Features.Conductor338Test do
  # dendral/conductor#338: the TechLead links and unlinks the Cards that a Card waits on with the tools link_blocker and
  # unlink_blocker. Each call goes through the real Endpoint and its MCP route, as the TechLead's session sends it
  # (test/features/conductor_311_test.exs), and ObanUniqueJob runs the Command with the real Gitea Adapter through the
  # Gitea twin (test/support/adapters/git_host/gitea/twin.ex), which holds each dependency.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper and the
  # test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-338.feature"

  import Phoenix.ConnTest
  import Plug.Conn, only: [put_req_header: 3]
  import Conductor.Test.APIRequests, only: [as: 3]

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Authorizer
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Scope
  alias Conductor.Test.CardText
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  # A Card whose text passes SpecValid (conductor#199), so only its blocker holds it in Draft.
  @text CardText.valid(
          story: """
          Feature: The Owner reads the report
            Scenario: The report names the Card
              Given a Card
              When the report runs
              Then the report holds it
          """,
          put: %{
            "Success Criteria" => "- The report names the Card in its first line. Test: unit"
          }
        )

  # Sat 2026-12-05, 1:00 PM EST: the time of the Poller pass after the move.
  @now ~U[2026-12-05 18:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)

    # The API reads the time from the StateKeeper (conductor#126). The test sends its own time, never the real clock's:
    # a Stop that a Clock Fact of the real time opens would end at `@now`, before it begins (conductor#351).
    :ok = Conductor.Test.APIRequests.clock_fact(@now)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    :ok
  end

  # Scenario: The TechLead unlinks a stale dependency

  defgiven ~r/^a Card in Build that waits on another Card\z/, _, _ do
    card = Twin.add_card()
    Twin.write_card(card, @text)
    blocker = Twin.add_card()
    Twin.depend(card, blocker)
    Twin.move(card, "Build")
    tick(card)
    pass(@now)
    assert [%Stop{cause: "blocked", began_at: @now, ended_at: nil}] = stops(card)
    {:ok, %{card: card, blocker: blocker}}
  end

  defwhen ~r/^the TechLead calls unlink_blocker with the Card and the other Card\z/,
          _,
          %{card: card, blocker: blocker} do
    {:ok, %{reply: call_tool(tech_lead(), "unlink_blocker", %{card: card, blocker: blocker})}}
  end

  defthen ~r/^the GitHost no longer lists the other Card as a blocker of the Card\z/,
          _,
          %{card: card, reply: reply} do
    assert %{"isError" => false, "content" => [%{"text" => text}]} = result(reply)
    assert Jason.decode!(text) == %{"kept" => "unlink_blocker", "card" => card}
    Oban.drain_queue(queue: :default)
    assert GitHost.blockers(card) == {:ok, []}
    :ok
  end

  defthen ~r/^the blocked Stop of the Card ends at the next pass\z/, _, %{card: card} do
    tick(card)
    pass(DateTime.add(@now, 60))
    assert [%Stop{cause: "blocked", ended_at: %DateTime{}}] = stops(card)
    # The Card is free: the Engineer starts.
    assert [_start] = FakeAISession.starts()
    :ok
  end

  # Scenario: The TechLead links a dependency

  defgiven ~r/^two Cards\z/, _, _ do
    {:ok, %{first: Twin.add_card(), second: Twin.add_card()}}
  end

  defwhen ~r/^the TechLead calls link_blocker with the first Card and the second Card\z/,
          _,
          %{first: first, second: second} do
    reply = call_tool(tech_lead(), "link_blocker", %{card: first, blocker: second})
    assert %{"isError" => false, "content" => [%{"text" => text}]} = result(reply)
    assert Jason.decode!(text) == %{"kept" => "link_blocker", "card" => first}
    Oban.drain_queue(queue: :default)
    :ok
  end

  defthen ~r/^the GitHost lists the second Card as a blocker of the first Card\z/,
          _,
          %{first: first, second: second} do
    assert {:ok, [%{card: ^second, open: true}]} = GitHost.blockers(first)
    :ok
  end

  # Scenario: An Engineer may not change a dependency

  defgiven ~r/^an Engineer's Scope\z/, _, _ do
    card = Twin.add_card()
    blocker = Twin.add_card()
    # An Engineer's token holds only while its Card is in Build or Review (Authenticator.Account).
    Twin.move(card, "Build")
    :ok = BoardActions.read_column(card)
    conn = as(build_conn(), LinuxUserHeader.card_user(card), Tokens.engineer(card))
    {:ok, %{card: card, blocker: blocker, conn: conn, scope: Scope.for_engineer(card)}}
  end

  defwhen ~r/^it sends link_blocker or unlink_blocker\z/,
          _,
          %{card: card, blocker: blocker, conn: conn, scope: scope} do
    params = %{card: card, blocker: blocker}

    answers =
      for name <- [:link_blocker, :unlink_blocker] do
        {Authorizer.authorize(scope, name, card),
         conn
         |> put_req_header("content-type", "application/json")
         |> post("/api/commands/#{name}", Jason.encode!(params))}
      end

    {:ok, %{answers: answers}}
  end

  defthen ~r/^the Authorizer refuses it\z/, _, %{answers: answers, card: card} do
    for {authorized, reply} <- answers do
      assert authorized == {:error, :unauthorized}
      assert json_response(reply, 403)["reason"] =~ "may not"
    end

    # Nothing reached the Git host.
    assert Oban.drain_queue(queue: :default) == %{
             cancelled: 0,
             discard: 0,
             failure: 0,
             snoozed: 0,
             success: 0
           }

    assert GitHost.blockers(card) == {:ok, []}
    :ok
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked
  # (test/features/conductor_122_test.exs).
  defp tick(card) do
    :ok = Sensors.GitHost.read(card)
    :ok = BoardActions.read_column(card)
    Oban.drain_queue(queue: :default)
  end

  # The Stop part of one Poller pass at `now`, then each Command it picked.
  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
  end

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp tech_lead, do: as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())

  defp call_tool(conn, name, arguments) do
    conn
    |> put_req_header("content-type", "application/json")
    |> put_req_header("accept", "application/json, text/event-stream")
    |> post(
      "/api/mcp",
      Jason.encode!(%{
        jsonrpc: "2.0",
        id: 1,
        method: "tools/call",
        params: %{name: name, arguments: arguments}
      })
    )
  end

  defp result(reply), do: json_response(reply, 200)["result"]
end
