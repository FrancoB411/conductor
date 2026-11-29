defmodule Conductor.FakeGitHost do
  @moduledoc """
  The test GitHost: an in-memory Adapter (an `Agent`) that holds each Card's column and its pull request, and counts
  each merge. The tests name it as the GitHost Adapter in config/test.exs, so the Sensors read it and the Commands act
  on it as they would on Gitea.
  """

  # Its own top-level boundary: a test GitHost implements the GitHost Adapter, and nothing else calls it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Adapters],
    exports: []

  use Agent

  @behaviour Conductor.Adapters.GitHost

  @spec start_link(term()) :: Agent.on_start()
  def start_link(_arg), do: Agent.start_link(fn -> %{} end, name: __MODULE__)

  @doc "A new Card in the Draft column, with no pull request."
  @spec add_card(String.t()) :: :ok
  def add_card(card),
    do:
      Agent.update(
        __MODULE__,
        &Map.put(&1, card, %{column: "Draft", pull_request: nil, merges: 0})
      )

  @doc "The Owner moves the Card into `column`."
  @spec move(String.t(), String.t()) :: :ok
  def move(card, column), do: change(card, &%{&1 | column: column})

  @doc "The Engineer opens a pull request for the Card, with `head` as its newest commit. CI has not reported yet."
  @spec open_pull_request(String.t(), String.t()) :: :ok
  def open_pull_request(card, head),
    do:
      change(card, &%{&1 | pull_request: %{number: 1, head: head, ci: "pending", merged: false}})

  @doc "CI passes on the Card's pull request."
  @spec ci_passed(String.t()) :: :ok
  def ci_passed(card), do: change(card, &put_in(&1, [:pull_request, :ci], "success"))

  @doc "How many times the Card's pull request was merged."
  @spec merges(String.t()) :: non_neg_integer()
  def merges(card), do: Agent.get(__MODULE__, &get_in(&1, [card, :merges]))

  @impl true
  def column(card), do: {:ok, Agent.get(__MODULE__, &get_in(&1, [card, :column]))}

  @impl true
  def pull_request(card), do: {:ok, Agent.get(__MODULE__, &get_in(&1, [card, :pull_request]))}

  @impl true
  def merge(card, head) do
    Agent.get_and_update(__MODULE__, fn cards ->
      case cards[card].pull_request do
        %{head: ^head, merged: false} ->
          merged = %{cards[card] | merges: cards[card].merges + 1}
          {:ok, Map.put(cards, card, put_in(merged, [:pull_request, :merged], true))}

        _other ->
          {{:error, :not_mergeable}, cards}
      end
    end)
  end

  defp change(card, fun), do: Agent.update(__MODULE__, &Map.update!(&1, card, fun))
end
