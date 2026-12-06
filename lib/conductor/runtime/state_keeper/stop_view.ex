defmodule Conductor.Runtime.StateKeeper.StopView do
  @moduledoc """
  The helper of `StateKeeper.StopRecorder` that reads what the Stops need, and gives no write of the `stops` table
  (conductor#53, conductor#222). Only the StopRecorder calls it.

  - `known/3`: at a Clock Fact, the open Stops, the Cards whose failed Command Oban runs again, and the newest refusal
    of the AI Coding Tool's guard of each Card that no prompt answered (`StateKeeper.RefusalRecorder`).
  - `of/2`: the view of one Card that `Conductor.Core.Stops` takes, from what the StateKeeper knows.
  - `to_do/4` and `put_read/2`: the to-do list of a Role (`Conductor.Core.ToDo`), with the reads of each pull Sensor.

  A read that fails gives `:error`; the helper of the table logs it, and the next Clock Fact tries again.
  """

  alias Conductor.Core.FailedCommands
  alias Conductor.Core.ToDo
  alias Conductor.Runtime.StateKeeper.RefusalRecorder
  alias Conductor.Runtime.StateKeeper.StopTable

  @typedoc "What the StateKeeper knows at a Clock Fact, for the view of each Card."
  @type known :: %{
          cards: map(),
          engineers: map(),
          green: map(),
          errors: %{String.t() => FailedCommands.t()},
          refused: map()
        }

  @typedoc "The Role of a to-do list."
  @type role :: ToDo.role()

  @typedoc "One item of a to-do list."
  @type item :: ToDo.item() | ToDo.deploy_item() | ToDo.sensor_item()

  @typedoc "The last result and the failed reads in a row of each pull Sensor, for the Owner's list (conductor#205)."
  @type sensor_reads :: ToDo.sensor_reads()

  @doc "Puts the result of one read of a pull Sensor into `reads` (`Conductor.Core.ToDo.put_read/2`, conductor#205)."
  @spec put_read(sensor_reads(), %{sensor: atom(), result: atom()}) :: sensor_reads()
  defdelegate put_read(reads, read), to: ToDo

  @doc """
  The open Stops by Card, and what the StateKeeper knows at a Clock Fact: its Cards `cards`, the Engineers by Card
  `engineers`, and the time since each Card in Review has its pull request green, `green`.
  """
  @spec known(map(), map(), map()) :: {:ok, %{String.t() => StopTable.stop()}, known()} | :error
  def known(cards, engineers, green) do
    with {:ok, open} <- StopTable.open(),
         {:ok, errors} <- StopTable.failed_cards(),
         {:ok, refused} <- RefusalRecorder.unanswered(engineers) do
      {:ok, open,
       %{cards: cards, engineers: engineers, green: green, errors: errors, refused: refused}}
    end
  end

  @doc "What the StateKeeper knows of `card` (`Conductor.Core.Stops.view/0`), from `known`."
  @spec of(String.t(), known()) :: map()
  def of(card, known) do
    %{
      stage: get_in(known.cards, [card, :walk, :stage]),
      closed?: get_in(known.cards, [card, :facts, :card, Access.key(:state)]) == "closed",
      ci: get_in(known.cards, [card, :facts, :pull_request, Access.key(:ci)]),
      unlinked: unlinked(card, get_in(known.cards, [card, :facts, :pull_request])),
      engineer: known.engineers[card],
      green_since: known.green[card],
      conductor_error: failed_text(known.errors[card]),
      review_spent?: review_spent?(get_in(known.cards, [card, :facts])),
      spec: spec(get_in(known.cards, [card, :facts])),
      refused: known.refused[card]
    }
  end

  # The text of the failed Command of a Card that Oban runs again, for its `conductor-error` Stop (conductor#284).
  defp failed_text(nil), do: nil
  defp failed_text(failed), do: FailedCommands.text(failed)

  @doc """
  The to-do list of `role` (`Conductor.Core.ToDo`): the unreachable Sensors of `sensors` (conductor#205) and the last
  failed Deploy `deploy_failed` (conductor#213) first, then the open Stops at `now`, the time of the last Clock Fact; no
  Stop before the first one. `:error` when the read fails.
  """
  @spec to_do(DateTime.t() | nil, map() | nil, sensor_reads(), role()) ::
          {:ok, [item()]} | :error
  def to_do(now, deploy_failed, sensors, role) do
    with {:ok, items} <- stop_items(now, role),
         do: {:ok, ToDo.sensors(sensors, role) ++ ToDo.deploy(deploy_failed, role) ++ items}
  end

  defp stop_items(nil, _role), do: {:ok, []}

  defp stop_items(now, role) do
    with {:ok, open} <- StopTable.open(), do: {:ok, ToDo.for_role(Map.values(open), role, now)}
  end

  # The rules that the text of a Card in Build or Review breaks (conductor#199): a Card in Draft waits for the Owner's
  # move, and a Card in Done is closed.
  defp spec(%{column: column, spec: spec}) when column in ["Build", "Review"], do: spec
  defp spec(_facts), do: []

  # True when the code review of the newest commit still blocks after the last fix try (conductor#165).
  defp review_spent?(%{
         code_review: %{commit: head, verdict: "stop"},
         pull_request: %{head: head}
       }),
       do: true

  defp review_spent?(_facts), do: false

  # The open pull request on the Card's branch that the Git host does not link to the Card, or nil (conductor#160).
  defp unlinked(card, %{unlinked: pull}) when is_integer(pull), do: %{card: card, pull: pull}
  defp unlinked(_card, _pull_request), do: nil
end
