defmodule Conductor.Runtime.StateKeeper.RefusalRecorder do
  @moduledoc """
  The helper of the StateKeeper that records each refusal by the AI Coding Tool's own guard of a call that its Card
  names, and gives the refusals that wait for a person (conductor#222; docs/decisions/20261205191436-a-guard-refusal-is-a-wait.md).
  It writes the `refusals` table through `StateKeeper.RefusalTable`. Only `StateKeeper.StopRecorder` calls it, so the
  StateKeeper stays the one owner of the table (guides/architecture/boundary.md, rule 11).

  At each Clock Fact, the StopRecorder puts the newest refusal of a Card that no prompt answered into the view of the
  Card, so `Conductor.Core.Stops` gives the Wait `guard-refused`. A prompt of the TechLead or of the Owner after the
  refusal, or a `tell_engineer` that is done, answers it: this helper marks it answered, and the Wait ends at the time
  of the answer (conductor#492).
  """

  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.Refusal
  alias Conductor.Core.Refusals
  alias Conductor.Runtime.StateKeeper.RefusalTable

  @typedoc "A refusal by the AI Coding Tool's own guard."
  @type refusal :: Refusal.t()

  @doc """
  Records `refusal`, a `Refusal` Fact, with `facts`, the Facts of its Card: the line of the Card's text that names the
  refused call (`Conductor.Core.Refusals.line/2`), and the newest commit of its pull request. Gives `:not_named` when
  no line names the call, and records nothing then; `:repeat` for the same call on the same commit again.
  """
  @spec record(refusal(), map()) :: :recorded | :repeat | :not_named | :error
  def record(%Refusal{} = refusal, facts) do
    case Refusals.line(body(facts), refusal) do
      nil ->
        :not_named

      line ->
        commit = get_in(facts, [:pull_request, Access.key(:head)]) || ""
        RefusalTable.record(%{refusal | line: line, commit: commit})
    end
  end

  @doc """
  The newest refusal that nobody answered of each Card, by Card, with `engineers` the Engineers by Card and `told` the
  time of the newest `tell_engineer` that is done, by Card (conductor#492). Each one that a person answered is marked
  answered at the time of the answer (`Conductor.Core.Refusals.answer/3`), and its Card is in the second map with that
  time, so its `guard-refused` Stop ends then. A failed mark keeps it, and the next Clock Fact tries again.
  """
  @spec unanswered(%{String.t() => Engineer.t()}, %{String.t() => DateTime.t()}) ::
          {:ok, %{String.t() => refusal()}, %{String.t() => DateTime.t()}} | :error
  def unanswered(engineers, told) do
    with {:ok, waiting} <- RefusalTable.waiting() do
      answers =
        for {card, refusal} <- waiting,
            answer = Refusals.answer(refusal, engineers[card], told[card]),
            answer != nil,
            RefusalTable.answer(card, DateTime.to_unix(answer)) == :ok,
            into: %{},
            do: {card, answer}

      {:ok, Map.drop(waiting, Map.keys(answers)), answers}
    end
  end

  defp body(%{card: %{body: body}}) when is_binary(body), do: body
  defp body(_facts), do: ""
end
