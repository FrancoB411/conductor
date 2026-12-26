defmodule Conductor.MenuBrowser do
  @moduledoc """
  Runs the browser tests of the side menu from a feature test: `test/visual/start_menu.spec.mjs` (conductor#363) and
  `test/visual/side_menu.spec.mjs` (conductor#383). `serve/0` starts Conductor on a free port; `run/5` runs one test of
  a spec by its name in the projects given, with `START_URL` set to the start page. `run_once/3` runs all tests of a
  test file with one start of Conductor and of Playwright (conductor#771). `slide_trace/2` makes a Chromium trace of
  one slide, and `slide_work/1` counts its work with `test/visual/slide_trace.mjs` (conductor#629).
  """

  import ExUnit.Assertions
  import ExUnit.Callbacks, only: [start_supervised!: 1]

  @visual Path.expand("../visual", __DIR__)

  @doc """
  Builds the assets and starts Conductor on a free port of 127.0.0.1: the URL of its start page, at the host of the
  endpoint's URL, so its check of the origin lets the LiveView socket in.
  """
  @spec serve() :: String.t()
  def serve do
    Mix.Task.run("tailwind", ["conductor"])
    Mix.Task.run("esbuild", ["conductor"])

    server =
      start_supervised!(
        {Bandit, plug: ConductorWeb.Endpoint, ip: :loopback, port: 0, startup_log: false}
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    "http://localhost:#{port}/"
  end

  @doc """
  Runs the test named `test` of `spec`, such as "side_menu.spec.mjs", in each of `projects`, against the start page at
  `url`. `test` may be a list of names: one Playwright run then runs them, in one project in the order of the spec.
  `env` gives more variables to the spec, such as `STEP_URL` (`Conductor.StepServer`). The list reporter prints
  "✓ <n> [<project>] › <spec>:<line>:<col> › <test> (<time>)" for each pass, and the run fails unless the test passes
  in each project.
  """
  @spec run(String.t(), String.t(), String.t() | [String.t()], [String.t()], [
          {String.t(), String.t()}
        ]) :: :ok
  def run(spec, url, test, projects, env \\ []) do
    tests = List.wrap(test)

    {output, status} =
      playwright(["--grep", Enum.join(tests, "|") | Enum.map(projects, &"--project=#{&1}")], [
        {"START_URL", url} | env
      ])

    assert status == 0, output
    Enum.each(tests, &assert_passed(output, spec, &1, projects))
  end

  @doc """
  Asserts that `test` of `spec` passed. `tests` names each browser test of the test file with its projects: the first
  call starts Conductor and runs all of them in one Playwright run, and each later call reads the result of that run
  (conductor#771). So a test file starts both once, and no Playwright worker waits: `--fully-parallel` gives a free
  worker the next test. Each call fails when any test of the run failed.

  Only for browser tests that change nothing on the server: two of them run at the same time.
  """
  @spec run_once(String.t(), %{String.t() => [String.t()]}, String.t()) :: :ok
  def run_once(spec, tests, test) do
    {output, status} =
      once({spec, tests}, fn ->
        args = ["--fully-parallel", "--grep", grep(tests) | projects(tests)]
        playwright(args, [{"START_URL", serve()}])
      end)

    assert status == 0, output
    assert_passed(output, spec, test, Map.fetch!(tests, test))
  end

  @doc """
  The result of `run`, which only the first call of a test run with this `key` runs. The tests that call it are not
  async, so two calls never run at the same time.
  """
  @spec once(term(), (-> result)) :: result when result: term()
  def once(key, run) do
    key = {__MODULE__, key}

    with nil <- :persistent_term.get(key, nil) do
      result = run.()
      :persistent_term.put(key, result)
      result
    end
  end

  # Playwright matches --grep with "<project> <spec> <test>", so each test runs only in its own projects.
  defp grep(tests),
    do: Enum.map_join(tests, "|", fn {test, on} -> "(?:#{Enum.join(on, "|")}) .*#{test}" end)

  defp projects(tests),
    do: tests |> Map.values() |> Enum.concat() |> Enum.uniq() |> Enum.map(&"--project=#{&1}")

  defp playwright(args, env),
    do:
      System.cmd("npx", ["playwright", "test" | args],
        cd: @visual,
        env: env,
        stderr_to_stdout: true
      )

  defp assert_passed(output, spec, test, projects) do
    file = Regex.escape(spec)

    for project <- projects do
      assert output =~ ~r/✓\s+\d+\s+\[#{project}\] › #{file}:\d+:\d+ › #{test} \(/u,
             "#{test} passes in #{project}:\n#{output}"
    end

    :ok
  end

  @doc """
  A Chromium trace of one slide of the side menu that ends `slide_ms` after the press, as `traceEvents`. The main
  thread runs a 10 ms task every 20 ms. `work` adds more: `{:long_task, ms}` adds a task of `ms` ms, and `:layout` a
  layout, each in the middle of the slide.
  """
  @spec slide_trace(pos_integer(), [{:long_task, pos_integer()} | :layout]) :: [map()]
  def slide_trace(slide_ms, work \\ []) do
    press = 1_000_000
    finish = press + slide_ms * 1000
    middle = div(press + finish, 2)
    on_main = %{"pid" => 7, "tid" => 1}

    marks =
      for {name, ts} <- [
            {"press", press},
            {"slide-frame-2", press + 33_000},
            {"slide-end", finish}
          ],
          do: Map.merge(on_main, %{"name" => name, "ph" => "R", "ts" => ts})

    tasks =
      for ts <- press..finish//20_000,
          do: Map.merge(on_main, %{"name" => "RunTask", "ph" => "X", "ts" => ts, "dur" => 10_000})

    added = for item <- work, do: Map.merge(on_main, added_event(item, middle))

    thread =
      Map.merge(on_main, %{
        "name" => "thread_name",
        "ph" => "M",
        "args" => %{"name" => "CrRendererMain"}
      })

    [thread | marks ++ tasks ++ added]
  end

  defp added_event({:long_task, ms}, ts),
    do: %{"name" => "RunTask", "ph" => "X", "ts" => ts, "dur" => ms * 1000}

  defp added_event(:layout, ts),
    do: %{"name" => "Layout", "ph" => "X", "ts" => ts, "dur" => 1_000}

  @doc """
  The work of the slide in `events`, as `test/visual/slide_trace.mjs` counts it for the browser test of the side menu:
  `%{"marks" => true, "longTasks" => [ms, ...], "layouts" => count}`. It writes the trace in a file of the system tmp
  folder, and removes it after the read.
  """
  @spec slide_work([map()]) :: map()
  def slide_work(events) do
    file = Path.join(System.tmp_dir!(), "slide-trace-#{System.unique_integer([:positive])}.json")
    File.write!(file, Jason.encode!(%{"traceEvents" => events}))

    try do
      {output, status} =
        System.cmd("node", ["slide_trace.mjs", file], cd: @visual, stderr_to_stdout: true)

      assert status == 0, output
      output |> String.split("\n", trim: true) |> List.last() |> Jason.decode!()
    after
      File.rm(file)
    end
  end
end
