defmodule Conductor.Features.Conductor327Test do
  # dendral/conductor#327: Conductor starts the Engineer of a Card whose repo name has capitals. The Linux user, the
  # Account and the session are `card-<repo>-<n>` in lowercase, as the root helper demands, and the Account maps back
  # to the Card as the Board names it. The steps run the real Claude Code Engineer with its stand-ins
  # (test/support/claude_code_test_setup.ex): the stand-in sudo runs the real root helper
  # (priv/adapters/shell/session-user-root.sh) in its test mode, so its name check refuses a name with capitals.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the Engineer in the app's config, puts the stand-ins first on the PATH of the whole VM,
  # and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-327.feature"

  import Ecto.Query, only: [from: 2]

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.WriteSettings
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Core.Facts.Column
  alias Conductor.Inputs.API.Authenticator.Account
  alias Conductor.Inputs.API.SettingsJob
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Scope
  alias Conductor.Test.APIRequests
  alias Conductor.Tokens

  @moduletag :tmp_dir

  @card "Dendral-Platform#716"
  @name "card-dendral-platform-716"

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    paths = TestSetup.setup(tmp)
    # The repo of the Card, with the capitals of its name, beside the repo of the setup.
    {_out, 0} =
      System.cmd("git", ["init", "--quiet", Path.join(paths.origin, "Dendral-Platform.git")])

    Fake.add_card(@card)
    {:ok, paths}
  end

  # Scenario: The Engineer of a Card of Dendral-Platform starts

  defgiven ~r/^the Card Dendral-Platform#716 is in Build\z/, _, _state do
    # The Board read: the Card's column, then the Build order (conductor#689).
    :ok = StateKeeper.update(%Column{card: @card, column: "Build"})
    :ok = StateKeeper.update(%BuildOrder{order: [@card]})
  end

  defwhen ~r/^Conductor starts its Engineer\z/, _, _state do
    File.write!(sudo_log(), "")
    {:ok, %{started: ClaudeCode.start(@card, "Build the Card")}}
  end

  defthen ~r/^the Linux user and the Account are card-dendral-platform-716\z/, _, %{homes: homes} do
    # The root helper made the user with the lowercase name: it refuses every name with a capital.
    assert sudo_log() |> File.read!() |> String.contains?("create #{@name}")
    assert CardUser.home(@card) == Path.join(homes, @name)
    assert File.dir?(CardUser.home(@card))
    assert Scope.for_engineer(@card).account == @name
  end

  defthen ~r/^the Engineer starts\z/, _, %{started: started} do
    assert started == :ok
    assert @name in ClaudeCode.engineers()

    # The Engineers Sensor gives the StateKeeper the running Engineer, and the StateKeeper marks the Board's Card.
    :ok = Engineers.read_all()
    assert get_in(:sys.get_state(StateKeeper), [:cards, @card, :engineer?])
  end

  # Scenario: The Account maps back to the Card as the Board names it

  defgiven ~r/^the Engineer Account card-dendral-platform-716\z/, _, _state do
    :ok = StateKeeper.update(%Column{card: @card, column: "Build"})

    # The API reads the time from the StateKeeper; the tests turn the Clock's first read off, so the step sends its own.
    :ok = APIRequests.clock_fact()
    {:ok, %{token: Tokens.engineer(@card)}}
  end

  # Each place that reads the Card of the Account: the Authenticator, and the API that hands the write of the
  # Engineer's settings, whose Command then writes the settings of the Card that the job names.
  defwhen ~r/^Conductor reads the Card of the Account\z/, _, %{token: token} do
    # SettingsJob reads the time from the StateKeeper, so the test sends its own Clock Fact first.
    :ok = APIRequests.clock_fact()
    :ok = SettingsJob.hand(@name, "session-start-1")

    # Only the job of the settings: the Clock Fact can also hand jobs for the Stops of other Cards in the StateKeeper.
    [args] =
      for args <- Repo.all(from(job in Oban.Job, select: job.args)),
          args["command"] == "write_settings",
          do: args

    {:ok,
     %{
       scope: Account.scope(@name, token, owner: "franco", conductor: "conductor"),
       job: args,
       settings: WriteSettings.run(Scope.system(), WriteSettings.__params__(args))
     }}
  end

  defthen ~r/^the Card is Dendral-Platform#716\z/, _, %{
    scope: scope,
    job: job,
    settings: settings
  } do
    assert {:ok, %Scope{account: @name, role: :engineer, card: @card}} = scope
    assert %{"card" => @name, "engineer" => @card} = job

    # The Engineer has no home in this scenario, so the Adapter finds no session of the Card to write.
    assert settings == :ok
  end

  defp sudo_log, do: System.fetch_env!("FAKE_SUDO_LOG")
end
