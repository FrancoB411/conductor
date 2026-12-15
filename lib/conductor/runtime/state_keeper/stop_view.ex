defmodule Conductor.Runtime.StateKeeper.StopView do
  @moduledoc """
  The helper of `StateKeeper.StopRecorder` that reads what the Stops need, and gives no write of the `stops` table
  (conductor#53, conductor#222). Only the StopRecorder calls it.

  - `known/3`: at a Clock Fact, the open Stops, the Cards whose failed Command Oban runs again or stopped, and the newest refusal
    of the AI Coding Tool's guard of each Card that no prompt answered (`StateKeeper.RefusalRecorder`).
  - `of/2`: the view of one Card that `Conductor.Core.Stops` takes, from what the StateKeeper knows.
  - `to_do/4` and `put_read/2`: the to-do list of a Role (`Conductor.Core.ToDo`), with the reads of each pull Sensor.

  A read that fails gives `:error`; the helper of the table logs it, and the next Clock Fact tries again.
  """

  alias Conductor.Core.Facts.Card
  alias Conductor.Core.FailedCommands
  alias Conductor.Core.Stops
  alias Conductor.Core.ToDo
  alias Conductor.Runtime.StateKeeper.RefusalRecorder
  alias Conductor.Runtime.StateKeeper.StopTable

  @typedoc "What the StateKeeper knows at a Clock Fact, for the view of each Card."
  @type known :: %{
          cards: map(),
          engineers: map(),
          green: map(),
          unreported: map(),
          merge_budget: pos_integer(),
          errors: %{String.t() => FailedCommands.t()},
          refused: map(),
          waiting: [String.t()],
          starting: %{String.t() => DateTime.t()}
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
  `engineers`, the time since each Card in Review has its pull request green, `times.green`, and the commit and the
  time since each Card in Build waits on a required check with no status, `times.unreported` (conductor#122), and the
  merge budget from the merge history, `times.merge_budget` (conductor#94), and the Cards that the newest Build queue
  holds, `times.waiting` (conductor#359), and the time since each Engineer starts with no hook yet, `times.starting`
  (conductor#472).
  """
  @spec known(map(), map(), %{
          green: map(),
          unreported: map(),
          merge_budget: pos_integer(),
          waiting: [String.t()],
          starting: %{String.t() => DateTime.t()}
        }) ::
          {:ok, %{String.t() => StopTable.stop()}, known()} | :error
  def known(
        cards,
        engineers,
        %{green: green, unreported: unreported, merge_budget: budget} = times
      ) do
    with {:ok, open} <- StopTable.open(),
         {:ok, errors} <- StopTable.failed_cards(),
         {:ok, refused} <- RefusalRecorder.unanswered(engineers) do
      {:ok, open,
       %{
         cards: cards,
         engineers: engineers,
         green: green,
         unreported: unreported,
         merge_budget: budget,
         errors: errors,
         refused: refused,
         waiting: times.waiting,
         starting: times.starting
       }}
    end
  end

  @doc "What the StateKeeper knows of `card` (`Conductor.Core.Stops.view/0`), from `known`."
  @spec of(String.t(), known()) :: map()
  def of(card, known) do
    pull_request = get_in(known.cards, [card, :facts, :pull_request])

    %{
      stage: get_in(known.cards, [card, :walk, :stage]),
      over: Stops.over(get_in(known.cards, [card, :facts]), get_in(known.cards, [card, :walk])),
      ci: pull_request && pull_request.ci,
      pull: pull_request && pull_request.number,
      unlinked: unlinked(card, pull_request),
      engineer: known.engineers[card],
      green_since: known.green[card],
      irreversible?: irreversible?(get_in(known.cards, [card, :facts, :card])),
      merge_budget: known.merge_budget,
      conductor_error: failed_text(known.errors[card]),
      review_spent?: review_spent?(get_in(known.cards, [card, :facts])),
      spec: spec(get_in(known.cards, [card, :facts])),
      refused: known.refused[card],
      blockers: blockers(get_in(known.cards, [card, :facts])),
      unreported: unreported(get_in(known.cards, [card, :facts]), known.unreported[card]),
      waiting?: card in known.waiting,
      starting: known.starting[card]
    }
  end

  # True when the Card has the label that marks it irreversible: only the Owner merges it (conductor#94).
  defp irreversible?(%Card{labels: labels}), do: Card.irreversible?(labels)
  defp irreversible?(_card), do: false

  # The text of the failed Command of a Card that Oban runs again or stopped, for its `conductor-error` Stop
  # (conductor#284, conductor#309).
  defp failed_text(nil), do: nil
  defp failed_text(failed), do: FailedCommands.text(failed)

  @doc """
  The newest commit of the Card's pull request when a check that master requires has no status on it (conductor#122),
  else nil: the commit that `StateKeeper.StopRecorder` keys the time since by.
  """
  @spec unreported_commit(map()) :: String.t() | nil
  def unreported_commit(%{
        required_checks: %{commit: head, required: required, reported: reported},
        pull_request: %{head: head, merged: false}
      })
      when is_binary(head) do
    if required -- reported == [], do: nil, else: head
  end

  def unreported_commit(_facts), do: nil

  # The open blockers of a Card that the Owner moved into Build or Review (conductor#122).
  defp blockers(%{column: column, blockers: blockers}) when column in ["Build", "Review"],
    do: blockers

  defp blockers(_facts), do: []

  # The required checks with no status on the newest commit, and the time that "No CI started after" passes for it
  # (conductor#122); nil when each one reported. The StopRecorder times the newest commit from the same Facts at the
  # same Clock Fact (`known/3`), so the timed commit is the newest one.
  defp unreported(%{required_checks: checks}, {commit, since}),
    do: %{
      commit: commit,
      checks: checks.required -- checks.reported,
      over: DateTime.add(since, no_ci_started_after())
    }

  defp unreported(_facts, nil), do: nil

  # The seconds after which a check that has no status names itself on the Card's Stop: the setting
  # `NO_CI_STARTED_AFTER` (config :conductor, :no_ci_started_after), 10 minutes when it is not set.
  defp no_ci_started_after, do: Application.get_env(:conductor, :no_ci_started_after) || 600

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
