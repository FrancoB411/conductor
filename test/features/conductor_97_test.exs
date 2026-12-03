defmodule Conductor.Features.Conductor97Test do
  # dendral/conductor#97: every Command, Query and webhook enters through the API (`/api`), where the Authenticator
  # proves who sent it (401) and the Authorizer decides what it may do (403). Each request goes through the real
  # Endpoint (Phoenix.ConnTest), with its parsers and its router.
  # The Linux user of a test request comes from the header of Conductor.Test.LinuxUserHeader, which config/test.exs
  # names in place of the read of /proc/net/tcp; Linux users are not made in a test.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the webhook scenario names the Gitea module as the GitHost Adapter in the app's config, and the
  # StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-97.feature"
  import Ecto.Query, only: [from: 2]
  import Phoenix.ConnTest
  import Plug.Conn

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Core.Facts.Column
  alias Conductor.Inputs.API.Queries
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.StateKeeperReads
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  # A form of a browser, as multipart/form-data with the boundary x.
  @multipart "--x\r\ncontent-disposition: form-data; name=\"card\"\r\n\r\nconductor#1\r\n--x--\r\n"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, conn: build_conn()}
  end

  # Scenario: Each Role gets its own Scope

  defgiven ~r/^the Owner's login with no token, the TechLead with its token, and the Engineer of Card A with its token\z/,
           _,
           %{conn: conn} do
    card_a = card_in("Build")
    owner = as(conn, LinuxUserHeader.owner(), nil)

    # The Owner reads the TechLead token from the running Conductor, and hands it to the TechLead.
    %{"token" => tech_lead_token} = json_response(get(owner, "/api/queries/tech_lead_token"), 200)

    callers = %{
      owner: owner,
      tech_lead: as(conn, LinuxUserHeader.conductor(), tech_lead_token),
      engineer: as(conn, LinuxUserHeader.conductor(), TokenFiles.engineer(card_a)),
      # The target design: the Engineer runs as its own Card's Linux user, and its token names the same Card.
      engineer_own_user: as(conn, card_user(card_a), TokenFiles.engineer(card_a))
    }

    {:ok, %{callers: callers, card_a: card_a}}
  end

  defwhen ~r/^each one sends the Query "who am I" to the API\z/, _, %{callers: callers} do
    {:ok,
     %{replies: Map.new(callers, fn {who, conn} -> {who, get(conn, "/api/queries/who_am_i")} end)}}
  end

  defthen ~r/^each reply names its own Account and Role, and the Engineer's reply names Card A\z/,
          _,
          %{replies: replies, card_a: card_a} do
    assert json_response(replies.owner, 200) == %{
             "account" => LinuxUserHeader.owner(),
             "role" => "owner",
             "card" => nil
           }

    assert json_response(replies.tech_lead, 200) == %{
             "account" => "dendral-tech-lead",
             "role" => "tech_lead",
             "card" => nil
           }

    engineer = %{"account" => card_user(card_a), "role" => "engineer", "card" => card_a}
    assert json_response(replies.engineer, 200) == engineer
    assert json_response(replies.engineer_own_user, 200) == engineer
  end

  # Scenario: The Authenticator refuses a caller it cannot prove

  defgiven ~r/^a request with no token, an expired token, a token of the other kind, or a token whose Card does not match the caller's Linux user\z/,
           _,
           %{conn: conn} do
    card = card_in("Build")
    done = card_in("Done")
    other = card_in("Build")
    card_user = card_user(card)

    requests = [
      no_token: as(conn, LinuxUserHeader.conductor(), nil),
      # The token of an Engineer whose Card is Done: it ended with its Card.
      expired: as(conn, LinuxUserHeader.conductor(), TokenFiles.engineer(done)),
      # The Linux user of an Engineer's Card with the TechLead's token.
      other_kind: as(conn, card_user, Tokens.tech_lead()),
      # The Linux user of one Card with the Engineer token of another Card.
      other_card: as(conn, card_user, TokenFiles.engineer(other)),
      # A token that no key of Conductor signed.
      forged: as(conn, LinuxUserHeader.conductor(), "SFMyNTY.forged.token"),
      # A Linux user that maps to no Account.
      stranger: as(conn, "mallory", Tokens.tech_lead()),
      # The Owner's browser, sent by a page of another site.
      browser:
        conn |> as(LinuxUserHeader.owner(), nil) |> put_req_header("origin", "https://evil.test"),
      # A page of a domain that points at 127.0.0.1 (DNS rebinding) sends its own name as the host.
      foreign_host: %{as(conn, LinuxUserHeader.owner(), nil) | host: "evil.test"},
      # A browser sends Sec-Fetch-Site with each request, a GET too.
      fetch_site:
        conn |> as(LinuxUserHeader.owner(), nil) |> put_req_header("sec-fetch-site", "cross-site")
    ]

    {:ok, %{requests: requests, jobs_before: jobs()}}
  end

  defwhen ~r/^the request reaches the API\z/, _, %{requests: requests} do
    # No Query may run for a refused request.
    Mimic.reject(&Queries.WhoAmI.run/1)
    replies = for {why, conn} <- requests, do: {why, get(conn, "/api/queries/who_am_i")}

    # The Owner's Command with a body that is not exactly JSON: a form of another site, or a tool that names no type.
    bodies =
      for {why, type, body} <- [
            {:form, "application/x-www-form-urlencoded", "card=conductor%231"},
            {:text, "text/plain", ~s({"card":"conductor#1"})},
            {:multipart, "multipart/form-data; boundary=x", @multipart},
            {:json_lookalike, "application/jsonp", ~s({"card":"conductor#1"})}
          ] do
        owner = as(build_conn(), LinuxUserHeader.owner(), nil)

        {why,
         owner
         |> put_req_header("content-type", type)
         |> post("/api/commands/start_engineer", body)}
      end

    # A tool that names no content type: Phoenix.ConnTest needs one for a body, so the request goes to the Endpoint
    # as Plug.Test builds it.
    no_type =
      :post
      |> Plug.Test.conn("/api/commands/start_engineer", ~s({"card":"conductor#1"}))
      |> as(LinuxUserHeader.owner(), nil)
      |> @endpoint.call(@endpoint.init([]))

    {:ok, %{replies: [{:no_type, no_type} | bodies] ++ replies}}
  end

  defthen ~r/^the API answers 401 with the reason, and no Command, Query or Sensor receives it\z/,
          _,
          %{replies: replies, jobs_before: jobs_before} do
    reasons =
      for {why, conn} <- replies, into: %{} do
        body = json_response(conn, 401)
        assert Map.keys(body) == ["error", "reason"], "#{why}: #{inspect(body)}"
        assert body["error"] == "unauthenticated"
        {why, body["reason"]}
      end

    assert reasons.no_token =~ "no token"
    assert reasons.expired =~ "is in Done"
    assert reasons.other_kind =~ "TechLead token"
    assert reasons.other_card =~ "names"
    assert reasons.forged =~ "invalid"
    assert reasons.stranger =~ "mallory"
    assert reasons.browser =~ "Origin"
    assert reasons.foreign_host =~ "evil.test"
    assert reasons.fetch_site =~ "Sec-Fetch-Site"

    for why <- [:form, :text, :multipart, :json_lookalike, :no_type],
        do: assert(reasons[why] =~ "application/json", "#{why}: #{reasons[why]}")

    # No refused request kept a Command: the jobs are those that the CommandPicker kept before the requests.
    assert jobs() == jobs_before
  end

  # Scenario: The Authorizer stays the gate

  defgiven ~r/^the Engineer of Card A with its own token\z/, _, %{conn: conn} do
    card_a = card_in("Build")
    card_b = card_in("Build")

    {:ok,
     %{
       engineer: as(conn, LinuxUserHeader.conductor(), TokenFiles.engineer(card_a)),
       card_a: card_a,
       card_b: card_b,
       jobs_before: jobs()
     }}
  end

  defwhen ~r/^it sends a Query for Card B, or a Command its Role may not send\z/,
          _,
          %{engineer: engineer, card_a: card_a, card_b: card_b} do
    {:ok,
     %{
       query: get(engineer, "/api/queries/card", %{"card" => card_b}),
       own: get(engineer, "/api/queries/card", %{"card" => card_a}),
       command: command(engineer, "start_engineer", %{"card" => card_a})
     }}
  end

  defthen ~r/^the API answers 403, and the reply names the action and the Role\z/,
          _,
          %{
            query: query,
            own: own,
            command: command,
            card_a: card_a,
            card_b: card_b,
            jobs_before: jobs_before
          } do
    assert %{"error" => "forbidden", "reason" => reason} = json_response(query, 403)
    assert reason =~ "read_card" and reason =~ "engineer" and reason =~ card_b

    assert %{"error" => "forbidden", "reason" => reason} = json_response(command, 403)
    assert reason =~ "start_engineer" and reason =~ "engineer"

    # Its own Card is open to it.
    assert json_response(own, 200) == %{"card" => card_a, "column" => "Build"}

    # The refused Command kept no job: the jobs are those that the CommandPicker kept before the requests.
    assert jobs() == jobs_before
  end

  # Scenario: A webhook from Gitea starts a read at once

  defgiven ~r/^Gitea sends the webhook of a Board move with Conductor's webhook secret\z/,
           _,
           %{conn: conn} do
    Twin.new_org()
    use_gitea_adapter()

    # The StateKeeper keeps the Cards of every test by name, so each Card has a repository of its own.
    card = Twin.add_card("hook-#{System.unique_integer([:positive])}")
    unread = Twin.add_card("hook-#{System.unique_integer([:positive])}")
    Twin.move(card, "Build")
    Twin.move(unread, "Build")

    {:ok,
     %{
       conn: conn,
       card: card,
       unread: unread,
       webhook: Twin.issue_webhook(card, webhook_secret()),
       forged: Twin.issue_webhook(unread, "not the secret")
     }}
  end

  defwhen ~r/^the API receives it\z/, _, %{conn: conn, webhook: webhook, forged: forged} do
    {:ok, %{reply: deliver(conn, webhook), forged_reply: deliver(conn, forged)}}
  end

  defthen ~r/^the Board Sensor reads that Card at once, and the CommandPicker gets its Event with no wait for a timer\z/,
          _,
          %{reply: reply, card: card} do
    assert json_response(reply, 202) == %{"read" => card}
    # No Poller runs in the tests: the Fact and the picked start come from the webhook alone.
    assert StateKeeperReads.facts(card).column == "Build"
    assert [%{"command" => "start_engineer"}] = jobs_of(card)
  end

  defthen ~r/^a webhook with a wrong secret gets 401, and no Sensor reads\z/,
          _,
          %{forged_reply: reply, unread: unread} do
    assert %{"error" => "unauthenticated", "reason" => reason} = json_response(reply, 401)
    assert reason =~ "signature"
    assert StateKeeperReads.facts(unread) == %{}
    assert jobs_of(unread) == []
  end

  # Scenario: No request is dropped in silence

  defgiven ~r/^a proven request that the API takes but cannot route, or whose receiver takes no action\z/,
           _,
           %{conn: conn} do
    owner = as(conn, LinuxUserHeader.owner(), nil)

    # A Card with no Fact yet, so the CommandPicker has kept no start of it: the Owner's start is the first.
    card = "conductor##{System.unique_integer([:positive])}"

    # A Card of Gitea that is not on the Board: a webhook names it, but the Board Sensor cannot read its column.
    Twin.new_org()
    use_gitea_adapter()
    off_board = Twin.add_card("hook-#{System.unique_integer([:positive])}")
    Twin.take_off_board(off_board)

    {:ok, %{owner: owner, card: card, conn: conn, off_board: off_board}}
  end

  defwhen ~r/^the API answers\z/,
          _,
          %{owner: owner, card: card, conn: conn, off_board: off_board} do
    first = command(owner, "start_engineer", %{"card" => card})

    replies = [
      no_query: get(owner, "/api/queries/no_such_query"),
      no_command: command(owner, "no_such_command", %{"card" => card}),
      wrong_method: get(owner, "/api/commands/start_engineer"),
      query_by_post:
        owner
        |> put_req_header("content-type", "application/json")
        |> post("/api/queries/who_am_i", "{}"),
      webhook_by_get: get(owner, "/api/webhooks/gitea"),
      no_route: get(owner, "/api/no_such_kind"),
      no_card_query: get(owner, "/api/queries/card"),
      no_card: command(owner, "start_engineer", %{}),
      # The same start again: ObanUniqueJob keeps the first and drops this one.
      repeat: command(owner, "start_engineer", %{"card" => card}),
      # A webhook of an event that names no Card.
      no_card_hook:
        deliver(conn, Twin.webhook("push", %{"ref" => "refs/heads/master"}, webhook_secret())),
      # A webhook of a Card that the Board Sensor cannot read.
      off_board_hook: deliver(conn, Twin.issue_webhook(off_board, webhook_secret()))
    ]

    {:ok, %{first: first, replies: replies, off_board: off_board}}
  end

  defthen ~r/^the reply names what happened and why, and the API never answers 200 for a request that did nothing\z/,
          _,
          %{first: first, replies: replies, card: card, off_board: off_board} do
    assert json_response(first, 202) == %{"kept" => "start_engineer", "card" => card}

    expected = [
      no_query: 404,
      no_command: 404,
      wrong_method: 405,
      query_by_post: 405,
      webhook_by_get: 405,
      no_route: 404,
      no_card_query: 422,
      no_card: 422,
      repeat: 409,
      no_card_hook: 422,
      off_board_hook: 502
    ]

    for {why, status} <- expected do
      assert %{"error" => _error, "reason" => reason} = json_response(replies[why], status)
      assert reason != "", "#{why} gives no reason"
    end

    assert json_response(replies[:no_query], 404)["reason"] =~ "no_such_query"
    assert json_response(replies[:no_command], 404)["reason"] =~ "no_such_command"
    assert json_response(replies[:wrong_method], 405)["reason"] =~ "POST"
    assert json_response(replies[:query_by_post], 405)["reason"] =~ "GET"
    assert json_response(replies[:webhook_by_get], 405)["reason"] =~ "POST"
    assert json_response(replies[:no_route], 404)["reason"] =~ "/api/no_such_kind"
    assert json_response(replies[:repeat], 409)["reason"] =~ "kept already"
    assert json_response(replies[:no_card_hook], 422)["reason"] =~ "push"
    assert json_response(replies[:no_card_query], 422)["reason"] =~ "parameter card"

    reason = json_response(replies[:off_board_hook], 502)["reason"]
    assert reason =~ off_board and reason =~ "not_in_project"
    assert StateKeeperReads.facts(off_board) == %{}
    assert [%{"command" => "start_engineer"}] = jobs_of(card)
  end

  # The args of each Command that ObanUniqueJob keeps.
  defp jobs, do: Repo.all(from(job in Oban.Job, select: job.args))

  defp jobs_of(card), do: Enum.filter(jobs(), &(&1["card"] == card))

  # A new Card whose Column Fact the StateKeeper holds: `column`.
  defp card_in(column) do
    card = "conductor##{System.unique_integer([:positive])}"
    :ok = StateKeeper.update(%Column{card: card, column: column})
    card
  end

  # The Linux user of a Card's own Engineer: `card-<repo>-<n>`.
  defp card_user(card), do: "card-" <> String.replace(card, "#", "-")

  # The request of the caller with Linux user `user` and the bearer `token` (none for nil), to this machine's API.
  defp as(conn, user, token) do
    conn =
      %{conn | host: "localhost"}
      |> put_req_header("accept", "application/json")
      |> LinuxUserHeader.put(user)

    if token, do: put_req_header(conn, "authorization", "Bearer " <> token), else: conn
  end

  # Posts the Command `name` with a JSON body, as a Role sends it.
  defp command(conn, name, params) do
    conn
    |> put_req_header("content-type", "application/json; charset=utf-8")
    |> post("/api/commands/#{name}", Jason.encode!(params))
  end

  # Posts a webhook as Gitea sends it: its headers and its raw JSON body.
  defp deliver(conn, {headers, body}) do
    headers
    |> Enum.reduce(conn, fn {name, value}, conn -> put_req_header(conn, name, value) end)
    |> put_req_header("content-type", "application/json")
    |> post("/api/webhooks/gitea", body)
  end

  defp webhook_secret,
    do:
      Application.fetch_env!(:conductor, Conductor.Inputs.API.Authenticator)[
        :gitea_webhook_secret
      ]

  defp use_gitea_adapter do
    host = Application.fetch_env!(:conductor, :git_host)
    Application.put_env(:conductor, :git_host, Gitea)
    on_exit(fn -> Application.put_env(:conductor, :git_host, host) end)
  end
end
