defmodule Conductor.Inputs.API.SettingsJob do
  @moduledoc """
  Hands the Command `write_settings` of one Account to ObanUniqueJob, through the EventBus, when one of its grants
  starts or ends, and at each start of the copy that does the work (guides/architecture/tool-policy.md, section 4;
  conductor#72). The Command carries the deny rules that the Account's live grants lift, so the settings of its session
  drop them while the grants live.

  Only a grant that names no Card lifts a rule of the settings. The settings refuse a Bash or a file call, which names
  no Card, so a grant for one Card lifts its rule in the hook only, for the calls that name that Card.
  """

  alias Conductor.Inputs.Sensors.Clock
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @doc """
  The work of a start: one Task that hands `write_settings` of the TechLead, with the rules of its live grants lifted,
  when the config turns it on (`at_start`). So ObanUniqueJob writes the file, not the start (boundary rule 5).
  """
  @spec children() :: [Supervisor.child_spec()]
  def children do
    if Application.fetch_env!(:conductor, __MODULE__)[:at_start],
      do: [Supervisor.child_spec({Task, &at_start/0}, id: __MODULE__)],
      else: []
  end

  # Hands `write_settings` of the TechLead for this start: each start is its own job.
  defp at_start,
    do: hand(Scope.tech_lead_account(), "start-#{Clock.now()}")

  @doc """
  Hands `write_settings` of `account`. `event` names the start or end of a grant (`grant-<id>-start`,
  `grant-<id>-end`), so each change is its own job.
  """
  @spec hand(String.t(), String.t()) :: :ok
  def hand(account, event) do
    {live, _late} = StateKeeper.live_grants(account, Clock.now())

    _kept_or_dropped =
      EventBus.hand(%{
        command: :write_settings,
        card: account,
        fingerprint: "#{account}:#{event}",
        lifted: for(%{card: nil, rule: rule} <- live, uniq: true, do: rule)
      })

    :ok
  end
end
