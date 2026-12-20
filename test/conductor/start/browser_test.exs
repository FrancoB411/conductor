defmodule Conductor.Start.BrowserTest do
  # dendral/conductor#363: the browser step of make start. Each test replaces each outside effect of
  # Conductor.Start.Browser.open/2, so no test opens a real browser.
  use ExUnit.Case, async: false

  alias Conductor.Start.Browser

  # The tests have no front door (config/test.exs), so the start page is on the port of Blue.
  @env %{"PORT" => "4011"}
  @url "http://127.0.0.1:4011/"

  # Tools with the programs of `on_path`, a Conductor that answers after `answers_after` tries, and each opener run sent
  # to the test.
  defp tools(on_path, answers_after \\ 0) do
    test = self()
    tries = :counters.new(1, [])

    %{
      find: &if(&1 in on_path, do: "/bin/" <> &1),
      answers?: fn _url ->
        :counters.add(tries, 1, 1)
        :counters.get(tries, 1) > answers_after
      end,
      run: fn program, args -> send(test, {:ran, program, args}) end,
      wait_ms: 10,
      step_ms: 1
    }
  end

  test "it opens the start page with xdg-open when Conductor answers" do
    assert Browser.open(@env, tools(["xdg-open", "open"], 3)) ==
             ["start: the browser opens the start page: #{@url}"]

    assert_received {:ran, "/bin/xdg-open", [@url]}
  end

  test "on WSL it opens the Windows browser first" do
    wsl = Map.put(@env, "WSL_DISTRO_NAME", "Ubuntu")

    Browser.open(wsl, tools(["xdg-open", "explorer.exe"]))
    assert_received {:ran, "/bin/explorer.exe", [@url]}

    Browser.open(wsl, tools(["xdg-open", "explorer.exe", "wslview"]))
    assert_received {:ran, "/bin/wslview", [@url]}
  end

  test "with no opener it says the URL, and runs nothing" do
    assert Browser.open(@env, tools([])) ==
             ["start: no browser opener is on PATH. Open the start page: #{@url}"]

    refute_received {:ran, _, _}
  end

  test "when Conductor does not answer in time it says the URL, and opens nothing" do
    assert Browser.open(@env, tools(["open"], 1_000)) ==
             ["start: Conductor did not answer at #{@url} yet. Open the start page when it does."]

    refute_received {:ran, _, _}
  end

  # Not async: the test changes the Deploy config of the app for its run.
  test "the start page is the front door when the config has one" do
    deploy = Application.fetch_env!(:conductor, Conductor.Runtime.Deploy)

    Application.put_env(
      :conductor,
      Conductor.Runtime.Deploy,
      Keyword.put(deploy, :front_door, 4010)
    )

    try do
      Browser.open(@env, tools(["xdg-open"]))
      assert_received {:ran, "/bin/xdg-open", ["http://127.0.0.1:4010/"]}
    after
      Application.put_env(:conductor, Conductor.Runtime.Deploy, deploy)
    end
  end

  test "a start by systemd opens no browser, and says the address of the start page from the config" do
    deploy = Application.fetch_env!(:conductor, Conductor.Runtime.Deploy)

    Application.put_env(
      :conductor,
      Conductor.Runtime.Deploy,
      Keyword.put(deploy, :front_door, 4010)
    )

    try do
      assert Browser.open(Map.put(@env, "CONDUCTOR_BROWSER", "off"), tools(["xdg-open"])) ==
               ["start: open the start page: http://127.0.0.1:4010/"]
    after
      Application.put_env(:conductor, Conductor.Runtime.Deploy, deploy)
    end

    refute_received {:ran, _, _}

    unit = File.read!("priv/systemd/conductor.service")
    assert unit =~ ~r/^Environment=CONDUCTOR_BROWSER=off\n/m
  end
end
