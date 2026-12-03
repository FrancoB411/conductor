defmodule Conductor.FakeEngineer do
  @moduledoc """
  The test Engineer: an in-memory Engineer Adapter (an `Agent`) that records each start and each Fresh Start with the
  first prompt it got, and each prompt of a red CI, and runs nothing. The tests
  name it as the Engineer Adapter in config/test.exs, so the StartEngineer Command acts on it as it would on a tool.
  """

  # Its own top-level boundary: a test Engineer implements the Engineer Adapter, and nothing else calls it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Adapters],
    exports: []

  use Agent

  @behaviour Conductor.Adapters.Engineer

  @spec start_link(term()) :: Agent.on_start()
  def start_link(_arg), do: Agent.start_link(fn -> [] end, name: __MODULE__)

  @doc "Each Card whose Engineer got a Fresh Start, in order."
  @spec fresh_starts() :: [String.t()]
  def fresh_starts,
    do:
      Agent.get(__MODULE__, fn events ->
        for {:fresh_start, card} <- Enum.reverse(events), do: card
      end)

  @doc "Each prompt of a red CI, as `{card, commit}`, in order."
  @spec prompts() :: [{String.t(), String.t()}]
  def prompts,
    do:
      Agent.get(__MODULE__, fn events ->
        for {:tell, card, commit} <- Enum.reverse(events), do: {card, commit}
      end)

  @doc "Each Card whose Engineer started, in order."
  @spec starts() :: [String.t()]
  def starts, do: for({card, _prompt} <- first_prompts(), do: card)

  @doc "The first prompt of each start, as `{card, prompt}`, in order (conductor#103)."
  @spec first_prompts() :: [{String.t(), String.t()}]
  def first_prompts,
    do:
      Agent.get(__MODULE__, fn events ->
        for {:start, card, prompt} <- Enum.reverse(events), do: {card, prompt}
      end)

  @impl true
  def running?(card), do: card in starts()

  @impl true
  def start(card, prompt), do: Agent.update(__MODULE__, &[{:start, card, prompt} | &1])

  @impl true
  def fresh_start(card, _prompt), do: Agent.update(__MODULE__, &[{:fresh_start, card} | &1])

  @impl true
  def tell(card, commit), do: Agent.update(__MODULE__, &[{:tell, card, commit} | &1])
end
