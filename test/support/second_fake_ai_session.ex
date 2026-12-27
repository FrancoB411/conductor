defmodule Conductor.SecondFakeAISession do
  @moduledoc """
  A second test Engineer, for the tests of a swap of the AI Coding Tool (conductor#212): an in-memory AI Session
  Adapter (an `Agent`) that records each restart with its model, and runs nothing. Its Engineer runs from its restart
  until its stop.
  """

  # Its own top-level boundary: a test Engineer implements the AI Session Adapter, and nothing else calls it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Adapters],
    exports: []

  use Agent

  @behaviour Conductor.Adapters.AISession

  @spec start_link(term()) :: Agent.on_start()
  def start_link(_arg),
    do: Agent.start_link(fn -> %{restarts: [], running: MapSet.new()} end, name: __MODULE__)

  @doc "Each restart, as `{card, model}`, in order."
  @spec restarts() :: [{String.t(), String.t() | nil}]
  def restarts, do: Agent.get(__MODULE__, &Enum.reverse(&1.restarts))

  # Each path is a file of the Card's clone that git tracks: the test Engineer has no clone.
  @impl true
  def file_facts(_card, path), do: %{inside: true, ignored: false, relative: path}

  @impl true
  def models, do: ["other-model"]

  @impl true
  def restart(card, _prompt, model),
    do:
      Agent.update(__MODULE__, fn state ->
        %{
          state
          | restarts: [{card, model} | state.restarts],
            running: MapSet.put(state.running, card)
        }
      end)

  @impl true
  def start(card, prompt), do: restart(card, prompt, nil)

  @impl true
  def running?(card), do: Agent.get(__MODULE__, &MapSet.member?(&1.running, card))

  @impl true
  def end_session(card),
    do: Agent.update(__MODULE__, &%{&1 | running: MapSet.delete(&1.running, card)})

  @impl true
  def stop(card), do: end_session(card)

  @impl true
  def fresh_start(_card, _prompt), do: :ok

  @impl true
  def tell(_card, _text), do: :ok

  @impl true
  def write_settings(_session, _lifted, _locked), do: :ok

  @impl true
  def allowed_commands(_session), do: []

  @impl true
  def engineers, do: []

  @impl true
  def token_use(_card, _since), do: {:ok, %{input: 0, cache_write: 0, output: 0, cache_read: 0}}

  # The second tool runs no TechLead: no line of the Owner.
  @impl true
  def prompts(_since), do: {:ok, []}

  @impl true
  def replies(_since), do: {:ok, []}
end
