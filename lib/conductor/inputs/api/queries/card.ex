defmodule Conductor.Inputs.API.Queries.Card do
  @moduledoc """
  The Queries of one Card:

  - `run/2`: its Board column, as the StateKeeper holds it (the Board Sensor's newest read, or the result of
    Conductor's own move or put in Draft, conductor#491; `unknown` before the first read since the start,
    conductor#649), and its Stops, the oldest first, each with its Cause, its
    start, its end and who ended it (conductor#94; the read of `StateKeeper.Stops`, which the tests of conductor#53 read
    too); and for a merged Card, the result of the Check `Shipped` with the word of its status pill: `Deploying` while
    its smoke tests on master have not reported, `Shipped` when they pass, and `Done` when they fail, with the warning
    on the Card (conductor#514); no `shipped` before the merge;
  - `ci_log/2`: why CI failed on its pull request, the failed lines of the log of each failed job of its newest commit,
    which the CILog Sensor reads with Conductor's own Git host token (`Conductor.Inputs.Sensors.CILog`, conductor#341).
    So an Engineer needs no Git host login or token.

  An Engineer reads only its own Card; the policy rule `own_card` of the Authorizer compares the Card of its Scope with
  this Card (conductor#97).
  """

  use Conductor.Query

  alias Conductor.Authorizer
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Scope

  @doc """
  The Card, its column and its Stops, when the Authorizer allows `scope` to read `card`; `{:error, reason}` when the
  StateKeeper cannot read the Stops.
  """
  @spec run(Scope.t(), String.t()) :: {:ok, map()} | {:error, term()}
  def run(%Scope{} = scope, card) do
    with :ok <- Authorizer.authorize(scope, :read_card, card),
         {:ok, stops} <- Stops.of_card(card) do
      answer = %{
        card: card,
        column: StateKeeper.column(card),
        stops: for(stop <- stops, do: Map.take(stop, [:cause, :began_at, :ended_at, :ended_by]))
      }

      {:ok, put_shipped(answer, Stops.shipped(card))}
    end
  end

  # A merged Card shows the result of Shipped; any other Card has no `shipped` key (conductor#514).
  defp put_shipped(answer, nil), do: answer
  defp put_shipped(answer, shipped), do: Map.put(answer, :shipped, shipped)

  @doc """
  The answer of the CILog Sensor for `card`, when the Authorizer allows `scope` to read it; `{:error, reason}` when the
  Sensor cannot read the pull request or a log.
  """
  @spec ci_log(Scope.t(), String.t()) :: {:ok, map()} | {:error, term()}
  def ci_log(%Scope{} = scope, card) do
    with :ok <- Authorizer.authorize(scope, :read_ci_log, card), do: Sensors.CILog.read(card)
  end
end
