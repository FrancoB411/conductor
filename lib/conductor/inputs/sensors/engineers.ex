defmodule Conductor.Inputs.Sensors.Engineers do
  @moduledoc """
  Reads which Engineer sessions run through the AI Session Adapter, and sends one `Engineers` Fact to the StateKeeper on
  each Poller pass (conductor#53). It changes nothing.

  It reads no state of a session: the hooks of each session reach the API, and the EngineerState Sensor gives the
  StateKeeper their Facts (conductor#121). So each Engineer of the Fact has its Card and its session only, and the
  StateKeeper adds the state of the session from its hooks. The Card is the Board's Card of the session's name
  (`Conductor.Scope.card_of/2`), with the capitals of its repo (conductor#327).

  Before the first read of the Board since the start, the StateKeeper holds no Cards of the Board, so `card_of/2`
  would name a Card of a repo with capitals in lowercase: a Card that does not exist. So until that read, the Sensor
  sends no Fact, and the Engineers stay unknown (conductor#649, conductor#689).

  It also asks whether the TechLead's session runs (conductor#291), and puts the answer in the Fact: `:running` or
  `:missing`. When `config :conductor, :tech_lead` is false (`TECH_LEAD=off`), it does not ask, and the Fact says nil,
  so Conductor starts no TechLead.
  """

  alias Conductor.Adapters.AISession, as: Adapter
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.Engineers
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @doc """
  Reads which Engineer sessions run, and sends them to the StateKeeper as one `Engineers` Fact; sends nothing before
  the first read of the Board since the start.
  """
  @spec read_all() :: :ok
  def read_all do
    if StateKeeper.board_read?(), do: send_engineers(StateKeeper.cards()), else: :ok
  end

  defp send_engineers(cards) do
    StateKeeper.update(%Engineers{
      engineers:
        for(
          session <- Adapter.engineers(),
          do: %Engineer{card: Scope.card_of(session, cards), session: session}
        ),
      tech_lead: tech_lead()
    })
  end

  defp tech_lead do
    cond do
      not Application.get_env(:conductor, :tech_lead, true) -> nil
      Adapter.tech_lead_running?() -> :running
      true -> :missing
    end
  end
end
