defmodule Conductor.Inputs.API.SettingsJob do
  @moduledoc """
  Hands the Command `write_settings` of one Account to ObanUniqueJob, through the EventBus, when one of its grants
  starts or ends (guides/architecture/tool-policy.md, section 4; conductor#72). The Command carries the deny rules that
  the Account's live grants lift, so the settings of its session drop them while the grants live.
  """

  alias Conductor.Inputs.Sensors.Clock
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper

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
        lifted: live |> Enum.map(& &1.rule) |> Enum.uniq()
      })

    :ok
  end
end
