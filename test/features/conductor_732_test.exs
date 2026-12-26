defmodule Conductor.Features.Conductor732Test do
  # conductor#732: the section Capacity of the Progress page shows how full the CI places, the CPU, the memory and the
  # disk are, and how long a CI job waits for a place. The CI Sensor reads the runs of the Gitea twin through the real
  # Gitea Adapter. A plug stands in for the store of the machine metrics, and answers in the form of the recorded
  # answers. The Owner opens the page through the real Endpoint. Each Then step reads the tiles by their ids.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process, and the test changes the store and the Git host in the app's config.
  use Cabbage.Feature, async: false, file: "conductor-732.feature"

  import ConductorWeb.DisplayLoads, only: [loaded: 1, shown: 2]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.MetricsStore.Store
  alias Conductor.BoardActions
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.SensorLoops
  alias Conductor.Runtime.StateKeeper

  @endpoint ConductorWeb.Endpoint

  @now Store.now()

  @workstation %{"host" => "Workstation-1"}
  @server %{"host" => "dendral-server"}
  @disk Map.merge(@server, %{"device" => "/dev/sda1", "mountpoint" => "/"})

  @from_store ~w(cpu_busy memory_workstation memory_server disk_server)

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _card} = BoardActions.start_board()
    MeasuresPass.run(DateTime.from_unix!(@now))
    Store.answer(workstation(20) ++ server())
    :ok
  end

  # Scenario: The CI places are full

  # Four jobs hold the places for 58.5 of the 60 minutes: 3.9 places on average.
  defgiven ~r/^all four CI places were busy in the last hour and jobs waited 14 minutes for one\z/,
           _,
           _context do
    ci(14)
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, _context do
    {:ok, view, _html} = live(build_conn(), "/progress")
    _html = loaded(view)
    {:ok, %{view: view}}
  end

  defthen ~r/^the section Capacity shows "(?<words>.+)" for the CI places\z/,
          %{words: words},
          %{view: view} do
    assert has_element?(view, "#performance-capacity h3", "Capacity")
    assert has_element?(view, "#performance-capacity #measure-ci_places")
    assert shown(view, "ci_places") == String.replace(words, " of", "of")
    assert has_element?(view, "#measure-ci_places-note", words)
    :ok
  end

  defthen ~r/^the wait for a CI place shows 14 minutes, in red\z/, _, %{view: view} do
    assert shown(view, "ci_wait") == "14min"
    assert has_element?(view, "#performance-capacity #measure-ci_wait[data-state=error]")
    assert has_element?(view, "#measure-ci_wait-note", "goal under 5 min")
    :ok
  end

  # Scenario: The CPU has room

  defgiven ~r/^the CPU of the workstation was 71% busy in the last hour\z/, _, _context do
    Store.answer(workstation(71) ++ server())
  end

  defthen ~r/^the CPU chart shows 71%, in green, with its budget\z/, _, %{view: view} do
    assert shown(view, "cpu_busy") == "71%"
    assert has_element?(view, "#performance-capacity #measure-cpu_busy[data-state=success]")
    assert has_element?(view, "#measure-cpu_busy-note", "budget 90%")
    assert has_element?(view, "#measure-cpu_busy-info [data-info-goal]", "budget 90%")
    :ok
  end

  # Scenario: The store of the machine metrics does not answer

  defgiven ~r/^VictoriaMetrics does not answer\z/, _, _context do
    ci(1)
    Store.silent()
  end

  defthen ~r/^each chart that needs it shows "(?<words>.+)"\z/, %{words: words}, %{view: view} do
    for name <- @from_store, do: assert(shown(view, name) == words)
    :ok
  end

  defthen ~r/^the other charts of the page show their values\z/, _, %{view: view} do
    assert has_element?(view, "#measure-ci_places-note", "3.9 of 4")
    assert shown(view, "ci_wait") == "1min"
    assert shown(view, "cards_merged") == "0/h"
    assert shown(view, "delays") == "0"
    refute has_element?(view, "#progress-error")
    :ok
  end

  # Scenario: The server sends no metrics yet

  defgiven ~r/^the store holds no sample of the server\z/, _, _context do
    Store.answer(workstation(20))
  end

  defthen ~r/^the two charts of the server show "(?<words>.+)"\z/,
          %{words: words},
          %{view: view} do
    for name <- ~w(memory_server disk_server), do: assert(shown(view, name) == words)
    assert shown(view, "cpu_busy") == "20%"
    assert shown(view, "memory_workstation") == "40%"
    :ok
  end

  # The charts of CI load until the first read of the CI Sensor, which fills them on the open page.
  test "the first read of CI since the start fills its two charts with no reload" do
    {:ok, view, _html} = live(build_conn(), "/progress")
    _html = loaded(view)

    for name <- ~w(ci_places ci_wait),
        do: assert(has_element?(view, "#measure-#{name}-value[data-loading]"))

    ci(2)
    _html = loaded(view)
    assert shown(view, "ci_wait") == "2min"
    assert has_element?(view, "#measure-ci_places-chart [data-run]")
  end

  defp workstation(cpu),
    do: [
      {:cpu, @workstation, Store.line(cpu, cpu)},
      {:memory, @workstation, Store.line(40, 40)}
    ]

  defp server, do: [{:memory, @server, Store.line(60, 60)}, {:disk, @disk, Store.line(50, 67)}]

  # The CI Sensor reads one run of four jobs that waited `minutes` for a place, and an older run.
  defp ci(minutes) do
    host = Application.fetch_env!(:conductor, :git_host)
    Application.put_env(:conductor, :git_host, Gitea)
    on_exit(fn -> Application.put_env(:conductor, :git_host, host) end)
    _org = Twin.new_org()

    :ok = Twin.commit_file("conductor", ".gitea/workflows/pr-qa.yml", workflow())
    :ok = Twin.ci_run("conductor", 1, "pr-qa.yml", @now - 7200, [job("lint-1", 0, 60)])
    held = 3510
    jobs = for n <- 1..4, do: job("lint-#{n}", minutes * 60, held)
    :ok = Twin.ci_run("conductor", 2, "pr-qa.yml", @now - held - minutes * 60, jobs)

    loop = SensorLoops.start(:ci, 5_000)
    assert {:ok, :normal} = Periodic.Test.sync_tick(loop, 10_000)
    _state = :sys.get_state(StateKeeper)
    Application.put_env(:conductor, :git_host, host)
    :ok
  end

  defp job(name, wait, took), do: %{name: name, wait: wait, took: took}

  defp workflow do
    jobs = for n <- 1..4, do: "  lint-#{n}:\n    runs-on: ubuntu-latest\n"
    "name: PR QA\non: pull_request\njobs:\n" <> Enum.join(jobs)
  end
end
