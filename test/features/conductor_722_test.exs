defmodule Conductor.Features.Conductor722Test do
  # conductor#722: the first read of the Measures Sensor ends fast on a busy day, a failed read runs again soon, and two
  # failed reads in a row show on the Owner's to-do list.
  # The setup restarts the StateKeeper, as a start or a Deploy does. The app's loop of the Measures Sensor
  # (`Conductor.Inputs.PollerPass.children/1`) ticks in manual mode, and reads through the real Gitea Adapter. A plug
  # stands in for Gitea: it waits before each answer, or fails.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process, and the test changes the Git host in the app's config.
  use Cabbage.Feature, async: false, file: "conductor-722.feature"

  # The failed reads log their crash.
  @moduletag :capture_log

  import Conductor.Test.APIRequests, only: [as: 3]
  import ConductorWeb.DisplayLoads, only: [loaded: 1]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.BoardActions
  alias Conductor.Inputs.PollerPass
  alias Conductor.Inputs.SensorLoops
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Conductor.Test.LinuxUserHeader
  alias Plug.Conn

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-21, 5:00 PM EST: the time of the first Clock Fact after the start.
  @now ~U[2026-12-21 22:00:00Z]

  # The test runs 5 times faster than the Story: 60 ms for each call, and 6 seconds for the read. One call at a time
  # takes over 18 seconds.
  @faster 5
  @call div(300, @faster)
  @limit div(30_000, @faster)

  # The ticks of the loop in 10 minutes, one each 30 seconds.
  @ticks 20

  setup tags do
    # `setup_sandbox/1` restarts the StateKeeper, as a start does.
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _card} = BoardActions.start_board()
    :ok = StopsPass.run(@now)
    %{conn: build_conn()}
  end

  # Scenario: The charts fill after a Deploy on a busy day

  defgiven ~r/^150 merges in the last 7 days and a Git host that answers each call in 300 ms\z/,
           _,
           %{conn: conn} do
    pulls = for n <- 1..150, do: pull(n)

    gitea(fn conn ->
      Process.sleep(@call)
      answer(conn, pulls)
    end)

    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert has_element?(view, "#measure-cards_merged-value[data-loading]")
    {:ok, %{view: view}}
  end

  defwhen ~r/^Conductor starts\z/, _, _context do
    # The first tick of the app's loop, as at a start. The loop stops a read that passes the limit.
    {:ok, %{read: sync_tick(SensorLoops.start(:measures, @limit))}}
  end

  defthen ~r/^the first read ends within 30 seconds\z/, _, %{read: read} do
    assert read == {:ok, :normal}
    :ok
  end

  defthen ~r/^each chart of the tray fills with no reload\z/, _, %{view: view} do
    # The same view: the page loads its snapshot again at the Event, with no new `live/2`.
    _html = loaded(view)

    # The CI Sensor fills two charts of the section Capacity (conductor#732).
    for section <- ~w(speed reliability),
        do: refute(has_element?(view, "#performance-#{section} [data-loading]"))

    assert has_element?(view, "#measure-cards_merged-chart [data-run]")
    :ok
  end

  # Scenario: The first read fails

  defgiven ~r/^a Git host that does not answer the first read\z/, _, _context do
    gitea(&Req.Test.transport_error(&1, :timeout))
    {:ok, %{loop: SensorLoops.start(:measures, @limit)}}
  end

  defwhen ~r/^that read ends\z/, _, %{loop: loop} do
    assert {:ok, {%Req.TransportError{reason: :timeout}, _stack}} = sync_tick(loop)
    :ok
  end

  defthen ~r/^the Measures Sensor reads again within 30 seconds, not after 10 minutes\z/,
          _,
          %{loop: loop} do
    # The app's loop ticks each 30 seconds.
    config = Application.fetch_env!(:conductor, Conductor.Runtime.Poller)

    assert [30_000] =
             for(
               %{id: :conductor_sensor_measures, start: {_module, _start, [opts]}} <-
                 PollerPass.children(Keyword.put(config, :enabled, true)),
               do: opts[:every]
             )

    # Gitea answers again: the next tick reads. After that read the pause is 10 minutes again.
    gitea(&answer(&1, []))
    assert sync_tick(loop) == {:ok, :normal}
    for _tick <- 2..@ticks, do: assert(sync_tick(loop) == {:error, :job_not_started})
    assert sync_tick(loop) == {:ok, :normal}
    :ok
  end

  # Scenario: The reads keep failing

  defgiven ~r/^two reads of the Measures Sensor in a row failed\z/, _, _context do
    gitea(&(&1 |> Conn.put_status(500) |> Req.Test.json(%{"message" => "down"})))
    loop = SensorLoops.start(:measures, @limit)
    for _read <- 1..2, do: assert({:ok, {:shutdown, "Gitea answered 500" <> _}} = sync_tick(loop))
    assert StateKeeperReads.sensor_reads()[:measures] == %{failures: 2, result: :error}
    :ok
  end

  defwhen ~r/^the Owner looks at the to-do list\z/, _, %{conn: conn} do
    owner = as(conn, LinuxUserHeader.owner(), nil)
    {:ok, %{to_do: json_response(get(owner, "/api/queries/to_do"), 200)}}
  end

  defthen ~r/^the list names the Measures Sensor as unreachable\z/, _, %{to_do: to_do} do
    assert [item] = for(%{"cause" => "sensor-unreachable"} = item <- to_do["items"], do: item)

    assert %{"sensor" => "measures", "waits_on" => "the Measures Sensor cannot read"} = item
    :ok
  end

  # Ticks the loop `name`, and waits until its scheduler has sent the `SensorRead` Fact of the read.
  defp sync_tick(name) do
    result = Periodic.Test.sync_tick(name, 60_000)
    _state = :sys.get_state(name)
    _state = :sys.get_state(StateKeeper)
    result
  end

  # The real Gitea Adapter is the Git host, and `plug` answers each of its calls.
  defp gitea(plug) do
    for {key, value} <- [
          {:git_host, Gitea},
          {Gitea,
           Keyword.put(Application.fetch_env!(:conductor, Gitea), :req_options, plug: plug)}
        ] do
      before = Application.fetch_env!(:conductor, key)
      Application.put_env(:conductor, key, value)
      on_exit(fn -> Application.put_env(:conductor, key, before) end)
    end
  end

  # Pull request `number` of the search, merged `number` hours before now: 150 hours are less than 7 days.
  defp pull(number) do
    %{
      "number" => number,
      "repository" => %{"full_name" => "dendral/conductor"},
      "pull_request" => %{
        "merged" => true,
        "merged_at" => DateTime.to_iso8601(DateTime.add(@now, -number * 3600))
      },
      "body" => "Closes ##{number}"
    }
  end

  defp answer(conn, pulls) do
    conn = Conn.fetch_query_params(conn)

    case {conn.query_params, Path.split(conn.request_path)} do
      {%{"type" => "pulls", "limit" => limit, "page" => page}, _search} ->
        [limit, page] = Enum.map([limit, page], &String.to_integer/1)
        Req.Test.json(conn, Enum.slice(pulls, (page - 1) * limit, limit))

      {%{"type" => "issues"}, _search} ->
        Req.Test.json(conn, [])

      # The repos whose comments the Sensor reads (conductor#596): this test is of the merges, so the stub gives none.
      {_params, ["/", "api", "v1", "orgs", "dendral", "repos"]} ->
        Req.Test.json(conn, [])

      {_params, ["/", "api", "v1", "repos", "dendral", "conductor", "pulls", number]} ->
        Req.Test.json(conn, %{
          "merged" => true,
          "merge_commit_sha" => "merge-#{number}",
          "head" => %{"sha" => "head-#{number}"}
        })

      {_params, ["/", "api", "v1", "repos", "dendral", "conductor", "commits", _sha, "status"]} ->
        Req.Test.json(conn, %{"statuses" => []})
    end
  end
end
