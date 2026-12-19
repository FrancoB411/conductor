defmodule Conductor.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      ConductorWeb,
      Conductor.Runtime,
      Conductor.Runtime.Deploy,
      Conductor.Inputs,
      Conductor.Inputs.API,
      Conductor.Tokens,
      Conductor.Adapters
    ]

  alias Conductor.Adapters.AISession
  alias Conductor.Inputs.API.SettingsJob
  alias Conductor.Inputs.PollerPass
  alias Conductor.Inputs.SensorReads
  alias Conductor.Inputs.Sensors.Clock
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.LoginWatch
  alias Conductor.Runtime.Poller
  alias Conductor.Tokens

  @impl true
  def start(_type, _args) do
    # Conductor writes a TechLead token for the TechLead's session (conductor#97). The Endpoint's key signs it, so it
    # holds after a start by hand (conductor#311).
    :ok = Tokens.write_tech_lead()
    # The end of each read of a pull Sensor becomes a SensorRead Fact (conductor#205).
    :ok = SensorReads.attach()

    # The Repo and the Endpoint start in each copy, so a standby serves its page and reads its tables. The work
    # starts only in the copy that holds the lock (Conductor.Runtime.Deploy, conductor#40), so two copies
    # never run a reconcile or an Oban queue at once.
    children = [
      ConductorWeb.Telemetry,
      Conductor.Runtime.Storage.Repo,
      {Ecto.Migrator,
       repos: Application.fetch_env!(:conductor, :ecto_repos), skip: skip_migrations?()},
      {DNSCluster, query: Application.get_env(:conductor, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Conductor.PubSub},
      # The reads of the CI log of the API's Query ci_log, each in its own process (conductor#341).
      Conductor.Inputs.Sensors.CILog,
      ConductorWeb.Endpoint,
      {Deploy.Supervisor,
       work: work(), front_door_plug: ConductorWeb.Endpoint, stop: &System.stop/1}
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Conductor.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # The StateKeeper first, so Oban's jobs and the Pollers of the Sensors find it; they stop in the other order. Then the
  # first Clock Fact, so each read of the time finds one (conductor#126). After Oban, the start hands the Command that
  # writes the settings of the TechLead's session (conductor#72). The watch of the Claude login comes last.
  defp work do
    pollers = Application.get_env(:conductor, Poller, [])

    [Conductor.Runtime.StateKeeper, Clock, {Oban, Application.fetch_env!(:conductor, Oban)}] ++
      SettingsJob.children() ++ PollerPass.children(pollers) ++ login_watch(pollers)
  end

  # Each Engineer runs as its Card's Linux user with a copy of the Claude login, so the watch of the login file copies
  # it again at each change, while the Pollers of the Sensors run (conductor#107, conductor#564).
  defp login_watch(pollers) do
    if Keyword.get(pollers, :enabled, false),
      do:
        for(
          path <- AISession.login_files(),
          do:
            Supervisor.child_spec(
              {LoginWatch, path: path, run: &AISession.renew_logins/0},
              id: {LoginWatch, path}
            )
        ),
      else: []
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    ConductorWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp skip_migrations? do
    # By default, sqlite migrations are run when using a release
    System.get_env("RELEASE_NAME") == nil
  end
end
