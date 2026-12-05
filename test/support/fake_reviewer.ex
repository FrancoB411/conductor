defmodule Conductor.FakeReviewer do
  @moduledoc """
  The test Reviewer (conductor#165): an in-memory Reviewer Adapter (an `Agent`) that gives the answer a test saved for
  each Card, one for each review, in order, records each call with the prompt and the ask it got, and runs nothing.
  The tests name it as the Reviewer Adapter in config/test.exs, so the ReviewCode Command acts on it as it would on a
  tool.

  A saved answer `{:error, reason}` is a call that failed, such as a model call that timed out (conductor#204): the
  review gives the error, and writes no comment.

  With no saved answer, or when no test started it, it answers with one Score row and no other row: a review that
  passes. So a test of the merge that does not care about the review still sees its Card merge.
  """

  # Its own top-level boundary: a test Reviewer implements the Reviewer Adapter, and nothing else calls it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Adapters],
    exports: []

  use Agent

  @behaviour Conductor.Adapters.Reviewer

  @pass "| SCORE | 9 | | | The test Reviewer passes every pull request. |"

  @spec start_link(term()) :: Agent.on_start()
  def start_link(_arg),
    do: Agent.start_link(fn -> %{answers: %{}, calls: []} end, name: __MODULE__)

  @doc "Saves `text`, or an error, as the answer of the next review of `card` that has no answer yet."
  @spec answer(String.t(), String.t() | {:error, term()}) :: :ok
  def answer(card, text),
    do:
      Agent.update(
        __MODULE__,
        &update_in(&1, [:answers, Access.key(card, [])], fn saved -> saved ++ [text] end)
      )

  @doc "Each call of a review of `card`, as `{prompt, ask}`, in order."
  @spec calls(String.t()) :: [{String.t(), String.t()}]
  def calls(card),
    do:
      Agent.get(__MODULE__, fn state ->
        for {^card, prompt, ask} <- Enum.reverse(state.calls), do: {prompt, ask}
      end)

  @impl true
  def review(card, prompt, ask) do
    text =
      if Process.whereis(__MODULE__),
        do: Agent.get_and_update(__MODULE__, &next(&1, {card, prompt, ask})),
        else: @pass

    case text do
      {:error, _reason} = error -> error
      text -> {:ok, %{text: text, model: "test-reviewer"}}
    end
  end

  # The next saved answer of the Card of `call`, or a pass, and the state with the answer taken and the call recorded.
  defp next(state, {card, _prompt, _ask} = call) do
    {text, rest} =
      case state.answers[card] do
        [text | rest] -> {text, rest}
        _none -> {@pass, []}
      end

    {text, %{state | answers: Map.put(state.answers, card, rest), calls: [call | state.calls]}}
  end
end
