defmodule Conductor.Features.Conductor505Test do
  # dendral/conductor#505: every Gitea link that Conductor writes starts with https://git.dendral.net/, the public host
  # of Gitea (`public_url` of the Gitea module, from GITEA_PUBLIC_URL), so the Owner opens it from any device. Conductor
  # still calls Gitea at `url` (GITEA_URL, http://127.0.0.1:3000 on the workstation).
  # The first scenario drives a real tech-lead-decision Stop on the Gitea twin (test/support/adapters/git_host/gitea/twin.ex)
  # and finds its item through the to-do Query. TellTechLead then types the list with the Card's link.
  # The second scenario replays a Gitea that builds its links as the real one does with `PUBLIC_URL_DETECTION=auto`:
  # the scheme of `X-Forwarded-Proto` (else http) and the request's `Host`. The Engineer of conductor#505 tested that
  # rule on the real Gitea 28.3 on Sat 2026-12-19: a list of the org's repos with `Host: git.dendral.net` and
  # `X-Forwarded-Proto: https` gave `"html_url":"https://git.dendral.net/dendral"`; `X-Forwarded-Host` changed nothing.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-505.feature"

  import Conductor.Test.APIRequests, only: [tech_lead_to_do: 2]
  import Phoenix.ConnTest, only: [build_conn: 0]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.Gitea.Twin.Route
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Test.CardText
  alias Plug.Conn
  alias Req.Test

  @public "https://git.dendral.net/"

  # Sat 2026-12-19, 10:00 AM EST.
  @t0 ~U[2026-12-19 15:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  # Scenario: The to-do list links a Card

  defgiven ~r/^a Card that waits on the Owner\z/, _, _ do
    _org = Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    card = Twin.add_card()
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)

    # The Engineer works, then ends its turn with no pull request and no CI: only a person moves the Card on (Rule 17
    # of `Conductor.Core.Stops`).
    HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go. <!-- from=conductor -->"})
    HookPass.send(card, "Stop", DateTime.add(@t0, 60), %{})
    tick(card)
    :ok = StopsPass.run(DateTime.add(@t0, 300))
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor writes the TechLead's to-do list\z/, _, %{card: card} do
    assert [%{"cause" => "tech-lead-decision"}] = tech_lead_to_do(build_conn(), card)

    # The TechLead's session is between turns, so at the next Clock Fact Conductor types the list into it
    # (`Conductor.Core.ToDoReads`), and TellTechLead runs. The test config starts no TechLead; this step turns it on,
    # as a workstation with no TECH_LEAD has it.
    old = Application.get_env(:conductor, :tech_lead)
    Application.put_env(:conductor, :tech_lead, true)
    on_exit(fn -> Application.put_env(:conductor, :tech_lead, old) end)
    FakeAISession.start(:tech_lead, "The first prompt.")
    HookPass.send(:tech_lead, "Stop", DateTime.add(@t0, 310), %{})
    :ok = StopsPass.run(DateTime.add(@t0, 320))
    Oban.drain_queue(queue: :default)
    assert [{:tech_lead, typed}] = FakeAISession.notices()
    {:ok, %{typed: typed}}
  end

  defthen ~r/^the Card's link starts with https:\/\/git.dendral.net\/\z/, _, %{
    card: card,
    typed: typed
  } do
    [repo, number] = String.split(card, "#")

    # The twin's test org rides in a header of each request; the Gitea module names the org of its config.
    org = Application.fetch_env!(:conductor, Gitea)[:org]

    assert typed =~
             "#{card} (#{@public}#{org}/#{repo}/issues/#{number}) waiting on the TechLead (tech-lead-decision)"

    refute typed =~ "127.0.0.1"
    :ok
  end

  # Scenario: Conductor still reaches Gitea on the workstation

  defgiven ~r/^Conductor calls Gitea at http:\/\/127.0.0.1:3000\z/, _, _ do
    # The replay sends each call to the real Gitea's url on the workstation, as the recorded cassettes hold it.
    assert Application.fetch_env!(:conductor, Twin)[:gitea_url] == "http://127.0.0.1:3000"
    test = self()

    Test.stub(Gitea, fn conn ->
      send(test, {:called, "#{conn.scheme}://#{conn.host}:#{conn.port}"})
      html_url = gitea_link(conn, "/dendral/conductor/issues/505")
      send(test, {:html_url, html_url})
      Test.json(conn, %{"number" => 505, "state" => "open", "body" => "", "html_url" => html_url})
    end)

    :ok
  end

  defwhen ~r/^Conductor reads a Card\z/, _, _ do
    {:ok, %{read: Route.cassette(fn -> Gitea.card("conductor#505") end)}}
  end

  defthen ~r/^the call succeeds, and the html_url of the answer starts with https:\/\/git.dendral.net\/\z/,
          _,
          %{read: read} do
    assert {:ok, %{state: "open"}} = read
    assert_received {:called, "http://127.0.0.1:3000"}
    assert_received {:html_url, html_url}
    assert html_url == @public <> "dendral/conductor/issues/505"
    :ok
  end

  # The link that Gitea writes for `path` with `PUBLIC_URL_DETECTION=auto`: the scheme of `X-Forwarded-Proto`, else
  # http, and the request's `Host`.
  defp gitea_link(conn, path) do
    scheme = conn |> Conn.get_req_header("x-forwarded-proto") |> List.first("http")
    host = conn |> Conn.get_req_header("host") |> List.first("#{conn.host}:#{conn.port}")
    "#{scheme}://#{host}#{path}"
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end
