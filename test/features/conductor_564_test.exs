defmodule Conductor.Features.Conductor564Test do
  # dendral/conductor#564: Conductor copies the Claude login to the Engineers when the login file changes, and a lost
  # login stops the Card with `logged-out`, whose Stop restarts the Engineer once. Before it, the Engineer of
  # conductor#548 sat logged out for about 6 hours with no Stop, while a timer copied the login every 5 minutes.
  # The steps send each hook through the real API route with the Engineer's token, run the Stops at fixed Clock
  # Facts, and run the picked Commands through ObanUniqueJob on the test Engineer, as conductor_512_test.exs does. The
  # login copy runs the real ClaudeCode Adapter with the stand-in tmux and sudo of test/fixtures/shell
  # (`ClaudeCode.TestSetup`); the test sends the events that inotify sends.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test changes the app's config and the PATH of the VM, and the StateKeeper and the test Engineer are
  # named processes.
  use Cabbage.Feature, async: false, file: "conductor-564.feature"

  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3, tech_lead_to_do: 2]

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Stops, as: CoreStops
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Prompts
  alias Conductor.Runtime.LoginWatch
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Test.CardText
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles

  @endpoint ConductorWeb.Endpoint

  @moduletag :tmp_dir

  @t0 ~U[2026-12-18 17:00:00Z]

  # The time after which a Stop shows, and the CommandPicker restarts a logged-out Engineer (`Conductor.Core.Stops`).
  @shown_after 120

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    card = Twin.add_card()
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)
    {:ok, card: card}
  end

  # Scenario: The login file changes

  defgiven ~r/^two Engineers run\z/, _, %{tmp_dir: tmp} do
    # TestSetup adds a Card of its own to the fake GitHost.
    start_supervised!(Fake)
    %{homes: homes, login: login} = TestSetup.setup(tmp)
    File.write!(login, login("old access"))

    for card <- ["conductor#7", "conductor#8"],
        do: :ok = ClaudeCode.start(card, Prompts.fill("engineer/first", card: card, number: "7"))

    {:ok, %{homes: homes, login: login}}
  end

  defwhen ~r/^Conductor's Claude login file changes\z/, _, %{login: login} do
    # The write comes before the watch, so the real watcher sees none of it: only the events below reach the watch.
    File.write!(login, login("new access"))
    watch = watch(login, &ClaudeCode.renew_logins/0)

    # Claude Code writes a temporary file and renames it over the login: inotify gives several events of one write.
    for events <- [[:moved_to], [:modified], [:modified, :closed]],
        do: send(watch, {:file_event, self(), {login, events}})

    :ok
  end

  defthen ~r/^Conductor writes the login into the home of each running Engineer once\z/,
          _,
          %{homes: homes} do
    # The copy writes into each home through the stand-in sudo, which takes a while on a busy machine.
    assert_receive :copied, 5_000
    refute_receive :copied, 200

    for user <- ["card-conductor-7", "card-conductor-8"] do
      copy = homes |> Path.join(user <> "/.claude/.credentials.json") |> File.read!()
      assert Jason.decode!(copy) == %{"claudeAiOauth" => %{"accessToken" => "new access"}}
    end

    :ok
  end

  # Scenario: An Engineer's turn ends on a login error

  defgiven ~r/^an Engineer works on card A\z/, _, %{card: card} do
    HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go. <!-- from=conductor -->"})
    :ok
  end

  defwhen ~r/^its session sends StopFailure with error authentication_failed\z/, _, %{card: card} do
    lose_login(card, later(10))
    :ok
  end

  defthen ~r/^card A gets the Stop logged-out, and its pill shows "Logged out"\z/, _, %{
    card: card
  } do
    assert %Stop{cause: "logged-out", began_at: began, text: text} = open_stop(card)
    assert began == later(10)
    assert text =~ "Failed to authenticate"
    assert CoreStops.pill("logged-out") == {"Logged out", :broke}
    :ok
  end

  defthen ~r/^Conductor writes the login and restarts the Engineer of card A once\z/,
          _,
          %{card: card} do
    # The Stop shows, and the CommandPicker restarts the Engineer: the start of a session writes the login. A later
    # Clock Fact of the same Stop restarts it no more.
    show_and_run(later(10 + @shown_after + 5))
    show_and_run(later(10 + @shown_after + 60))
    assert restarts(card) == 1
    :ok
  end

  # Scenario: The restart works

  defgiven ~r/^card A has the Stop logged-out, and Conductor restarted its Engineer\z/,
           _,
           %{card: card} do
    HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go. <!-- from=conductor -->"})
    lose_login(card, later(10))
    show_and_run(later(10 + @shown_after + 5))
    assert restarts(card) == 1
    assert %Stop{cause: "logged-out"} = open_stop(card)
    :ok
  end

  defwhen ~r/^the Engineer sends UserPromptSubmit\z/, _, %{card: card} do
    HookPass.send(card, "UserPromptSubmit", later(200), %{
      "prompt" => "Go. <!-- from=conductor -->"
    })

    StopsPass.run(later(210))
    :ok
  end

  defthen ~r/^the Stop logged-out ends\z/, _, %{card: card} do
    assert [%Stop{cause: "logged-out", ended_at: ended, ended_by: "conductor"}] = stops(card)
    assert ended == later(200)
    assert open_stop(card) == nil
    :ok
  end

  # Scenario: The login itself is out of date

  defgiven ~r/^Conductor restarted the Engineer of card A\z/, _, %{card: card} do
    HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go. <!-- from=conductor -->"})
    lose_login(card, later(10))
    show_and_run(later(10 + @shown_after + 5))
    assert restarts(card) == 1

    # The new session gets its first prompt.
    HookPass.send(card, "UserPromptSubmit", later(200), %{
      "prompt" => "Go. <!-- from=conductor -->"
    })

    :ok
  end

  defwhen ~r/^its session sends StopFailure with error authentication_failed again\z/,
          _,
          %{card: card} do
    lose_login(card, later(210))
    show_and_run(later(210 + @shown_after + 5))
    show_and_run(later(210 + @shown_after + 60))
    :ok
  end

  defthen ~r/^Conductor does not restart it again, and the TechLead's to-do list shows card A as "logged out"\z/,
          _,
          %{card: card} do
    assert restarts(card) == 1
    assert %Stop{cause: "logged-out", text: text} = open_stop(card)
    assert text =~ "failed again after Conductor restarted the Engineer"

    assert [%{"cause" => "logged-out", "waits_on" => "logged out"}] =
             tech_lead_to_do(build_conn(), card)

    :ok
  end

  # Scenario: No timer

  defgiven ~r/^Conductor runs\z/, _, %{tmp_dir: tmp} do
    # Production names no timer of the login: the config has no `login_every`, and the login has a watch.
    config =
      Config.Reader.read!("config/config.exs", env: :prod)[:conductor][Conductor.Runtime.Poller]

    refute Keyword.has_key?(config, :login_every)
    File.write!(login_file(tmp), login("access"))
    {:ok, %{watch: watch(login_file(tmp), fn -> :ok end)}}
  end

  defwhen ~r/^5 minutes pass and the login file does not change\z/, _, %{watch: watch} do
    # The watch keeps no timer while no event comes: no clock runs in it.
    assert %{timer: nil} = :sys.get_state(watch)
    :ok
  end

  defthen ~r/^Conductor writes no login\z/, _, %{watch: watch} do
    refute_receive :copied, 200
    assert %{timer: nil} = :sys.get_state(watch)
    :ok
  end

  # The login watch of `path`. The test sends the events in the form of `FileSystem`. `run` copies; the test hears of
  # each copy.
  defp watch(path, run) do
    test = self()

    start_supervised!(
      {LoginWatch,
       path: path,
       run: fn ->
         run.()
         send(test, :copied)
       end}
    )
  end

  defp login_file(tmp), do: Path.join(tmp, "credentials.json")

  defp login(access),
    do: Jason.encode!(%{"claudeAiOauth" => %{"accessToken" => access, "refreshToken" => "r"}})

  # The session of `card` loses its login at `at`: the hook script sends the StopFailure hook of the real input to the
  # API with the Engineer's token, after a Clock Fact at that time. The next Clock Fact, 5 seconds later, starts the
  # Stop.
  defp lose_login(card, at) do
    :ok = StopsPass.run(at)
    input = File.read!("test/fixtures/hooks/stop_failure_login.json") |> Jason.decode!()

    reply =
      build_conn()
      |> as(LinuxUserHeader.card_user(card), TokenFiles.engineer(card))
      |> put_req_header("content-type", "application/json")
      |> post("/api/hooks/stop_failure", Jason.encode!(input["input"]))

    assert %{"recorded" => %{"hook" => "StopFailure"}} = json_response(reply, 200)
    :ok = StopsPass.run(DateTime.add(at, 5))
  end

  # A Clock Fact at `at`, then each Command that it picked runs.
  defp show_and_run(at) do
    StopsPass.run(at)
    Oban.drain_queue(queue: :default)
  end

  # The restarts of the Engineer of `card`: each restart of the test Engineer ends its session and starts it again.
  defp restarts(card),
    do: Enum.count(FakeAISession.calls(), &match?({:stop, ^card}, &1))

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp open_stop(card), do: Enum.find(stops(card), &(&1.ended_at == nil))

  defp later(seconds), do: DateTime.add(@t0, seconds)
end
