defmodule Conductor.LandingBrowser do
  @moduledoc """
  Runs the browser tests of `test/visual/landing.spec.mjs` from a feature test (conductor#46, conductor#364): it builds
  the assets, starts Conductor on a free port of 127.0.0.1 (as localhost) and runs the tests whose names match, in the landing
  projects of `test/visual/playwright.config.mjs`. The projects `landing-*` stop motion, as a browser that asks for
  reduced motion, and run each test. The projects `landing-motion-*` allow motion, and run only the tests with the tag
  `@motion`, which need it (conductor#774).
  """

  import ExUnit.Assertions
  import ExUnit.Callbacks, only: [start_supervised!: 1]

  alias Conductor.BrowserAssets
  alias Conductor.OncePerRun

  @visual Path.expand("../visual", __DIR__)

  @doc "The projects that stop motion."
  @spec reduced() :: [String.t()]
  def reduced, do: ~w(landing-1440 landing-390)

  @doc "The projects that allow motion."
  @spec motion() :: [String.t()]
  def motion, do: ~w(landing-motion-1440 landing-motion-390)

  @doc "The app's stylesheet and scripts; each built once in a test run."
  @spec build_assets() :: :ok
  def build_assets do
    BrowserAssets.stylesheet()
    BrowserAssets.scripts()
  end

  @doc """
  Runs the tests of landing.spec.mjs named in `tests`, in each landing project, against Conductor on a free port.
  Returns the output of the run, which must succeed. A test file gives all its browser tests in each call: the first
  call starts Conductor and Playwright, and each later call reads the result of that run (conductor#771).
  """
  @spec run([String.t()]) :: String.t()
  def run(tests) do
    {output, status} =
      OncePerRun.get({__MODULE__, tests}, fn ->
        playwright(Enum.join(tests, "|"), serve(), ["--fully-parallel"])
      end)

    assert status == 0, output
    output
  end

  # Starts Conductor: the URL of its landing page.
  defp serve do
    build_assets()

    server =
      start_supervised!(
        {Bandit, plug: ConductorWeb.Endpoint, ip: :loopback, port: 0, startup_log: false}
      )

    # The host of the endpoint URL, localhost: the start page's LiveView socket (conductor#387) checks the origin.
    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    "http://localhost:#{port}/landing"
  end

  @doc """
  Runs the tests of landing.spec.mjs whose names match `tests`, in each landing project, against the landing page at
  `url`, such as the page of the built site (conductor#375). Returns the output of the run, which must succeed.
  """
  @spec run(String.t(), String.t()) :: String.t()
  def run(tests, url) do
    {output, status} = playwright(tests, url, [])
    assert status == 0, output
    output
  end

  defp playwright(tests, url, args) do
    BrowserAssets.designs()
    projects = Enum.map(reduced() ++ motion(), &"--project=#{&1}")

    System.cmd("npx", ["playwright", "test", "--grep", tests | args ++ projects],
      cd: @visual,
      env: [{"LANDING_URL", url}],
      stderr_to_stdout: true
    )
  end

  @doc """
  Asserts that the test passed in each of the projects. The list reporter prints one line for each test and project:
  "✓ <n> [<project>] › landing.spec.mjs:<line>:<col> › <test> (<time>)".
  """
  @spec assert_passed(String.t(), String.t(), [String.t()]) :: :ok
  def assert_passed(output, test, projects) do
    for project <- projects do
      assert output =~ ~r/✓\s+\d+\s+\[#{project}\] › landing\.spec\.mjs:\d+:\d+ › #{test} \(/u,
             "#{test} passes in #{project}:\n#{output}"
    end

    :ok
  end
end
