defmodule Conductor.MenuBrowser do
  @moduledoc """
  Runs the browser tests of the side menu from a feature test: `test/visual/start_menu.spec.mjs` (conductor#363) and
  `test/visual/side_menu.spec.mjs` (conductor#383). `serve/0` starts Conductor on a free port; `run/4` runs one test of
  a spec by its name in the projects given, with `START_URL` set to the start page.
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
  `url`. `env` gives more variables to the spec, such as `STEP_URL` (`Conductor.StepServer`). The list reporter prints
  "✓ <n> [<project>] › <spec>:<line>:<col> › <test> (<time>)" for each pass, and the run fails unless the test passes
  in each project.
  """
  @spec run(String.t(), String.t(), String.t(), [String.t()], [{String.t(), String.t()}]) :: :ok
  def run(spec, url, test, projects, env \\ []) do
    {output, status} =
      System.cmd(
        "npx",
        ["playwright", "test", "--grep", test | Enum.map(projects, &"--project=#{&1}")],
        cd: @visual,
        env: [{"START_URL", url} | env],
        stderr_to_stdout: true
      )

    assert status == 0, output
    file = Regex.escape(spec)

    for project <- projects do
      assert output =~ ~r/✓\s+\d+\s+\[#{project}\] › #{file}:\d+:\d+ › #{test} \(/u,
             "#{test} passes in #{project}:\n#{output}"
    end

    :ok
  end
end
