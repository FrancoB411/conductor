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
      Conductor.Tokens,
      Conductor.Adapters,
      Conductor.Scope
    ]

  require Logger

  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Poller

  @impl true
  def start(_type, _args) do
    # The secret of the tokens lives only in memory. A start by hand makes a new one, which ends every token; a standby
    # takes the secret of the copy that started it. Conductor writes a TechLead token for the TechLead's session
    # (conductor#97).
    :ok = Conductor.Tokens.start_secret()
    :ok = Conductor.Tokens.write_tech_lead()
    write_tech_lead_settings()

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
      ConductorWeb.Endpoint,
      {Deploy.Supervisor, work: work(), stop: &System.stop/1}
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Conductor.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # The settings of the TechLead's session hold the deny rules of the tool policy and its hooks (conductor#72). A
  # failed write stops no start: the API still refuses each refused command of the TechLead.
  # shortcut: the start lifts no rule of a live grant of the TechLead; upgrade: the start reads the live grants.
  defp write_tech_lead_settings do
    case Conductor.Adapters.Engineer.write_settings(Conductor.Scope.tech_lead_account(), []) do
      :ok -> :ok
      {:error, reason} -> Logger.error("the TechLead's settings: #{inspect(reason)}")
    end
  end

  # The StateKeeper first, so Oban's jobs and the Pollers find it; they stop in the other order.
  defp work do
    [Conductor.Runtime.StateKeeper, {Oban, Application.fetch_env!(:conductor, Oban)}] ++
      Poller.children(&Board.read_all/0, Application.get_env(:conductor, Poller, []))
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
