defmodule Conductor.Inputs.API.SettingsJob do
  @moduledoc """
  Hands the Command `write_settings` of one Account to ObanUniqueJob, through the EventBus, when one of its grants
  starts or ends, at each start of the copy that does the work, and at each start of a session of the Account
  (guides/architecture/tool-policy.md, sections 2 and 4; conductor#72, conductor#126). The Command carries the deny
  rules that the Account's live grants lift, so the settings of its session drop them while the grants live.

  Only a grant that names no Card lifts a rule of the settings. The settings refuse a Bash or a file call, which names
  no Card, so a grant for one Card lifts its rule in the hook only, for the calls that name that Card.

  For an Engineer, the Command also carries its Card as the Board names it, which the API reads from the Account with
  the Board's Cards (`Conductor.Scope.card_of/2`, conductor#327), and the locked files that the settings deny: each
  locked file of the Card's repo that its Implementation Plan does not name (`Conductor.Inputs.Sensors.EngineerFiles`,
  conductor#126). The TechLead's settings deny none.
  """

  alias Conductor.Inputs.Sensors.EngineerFiles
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
    do: hand(Scope.tech_lead_account(), "start-#{StateKeeper.now()}")

  @doc """
  Hands `write_settings` of `account`. `event` names the start or end of a grant (`grant-<id>-start`,
  `grant-<id>-end`) or of a session (`session-start-<time>`), so each change is its own job; the Reason of the Command
  names it (conductor#59).
  """
  @spec hand(String.t(), String.t()) :: :ok
  def hand(account, event) do
    {live, _late} = StateKeeper.live_grants(account, StateKeeper.now())

    # The Card of an Engineer's Account as the Board names it (conductor#327); nil for the TechLead.
    engineer = Scope.card_of(account, StateKeeper.cards())

    _kept_or_dropped =
      EventBus.hand(
        %{
          command: :write_settings,
          card: account,
          fingerprint: "#{account}:#{event}",
          lifted: for(%{card: nil, rule: rule} <- live, uniq: true, do: rule),
          locked: locked(engineer),
          engineer: engineer
        },
        %{event: event}
      )

    :ok
  end

  # The locked files that the settings of the Engineer of `card` deny; none for the TechLead.
  defp locked(nil), do: []
  defp locked(card), do: EngineerFiles.locked(card)
end
