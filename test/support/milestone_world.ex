defmodule Conductor.MilestoneWorld do
  @moduledoc """
  The milestones of the Progress page, for the tests of its Milestones panel and its tray (conductor#485,
  conductor#497): `record/1` records a Dependencies Fact as the GitHost Sensor writes it. Each test runs its Engineers
  itself, through the board reconcile and the hooks, as the passes of the hooks and the Stops live in the boundary of
  the Sensors (`Conductor.Inputs.StopsPass`).
  """

  # Its own top-level boundary: only the feature tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      Conductor.Core,
      Conductor.Adapters.GitHost.Fake,
      Conductor.Runtime
    ],
    exports: []

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.Dependencies
  alias Conductor.Runtime.StateKeeper

  @typedoc """
  A milestone: its id, its title, and each of its Cards with `{open, blockers}`, or `{open, blockers, column}` for a
  Card that the Fact names in a Board column (conductor#569); the column of any other Card is nil.
  """
  @type milestone ::
          {pos_integer(), String.t(),
           %{
             String.t() => {boolean(), [String.t()]} | {boolean(), [String.t()], String.t() | nil}
           }}

  @doc """
  Records the Dependencies Fact of `milestones`. Each open Card is on the Board in Draft, with the key of its milestone,
  and the test GitHost holds it.
  """
  @spec record([milestone()]) :: :ok
  def record(milestones) do
    members = Map.new(milestones, fn {_id, title, cards} -> {title, members(cards)} end)
    counts = Map.new(milestones, fn {id, title, cards} -> {title, count(id, title, cards)} end)
    roadmap = counts[milestones |> hd() |> elem(1)]

    fact = %Dependencies{
      cards: %{},
      milestone: roadmap,
      board: board(members),
      milestones: counts
    }

    :ok = StateKeeper.update(%{fact | members: members, other_blockers: other_blockers(members)})
  end

  defp members(cards),
    do:
      Map.new(cards, fn {card, held} ->
        {open, blockers, column} = with_column(held)
        {card, %{title: "Card #{card}", open: open, blockers: blockers, column: column}}
      end)

  defp with_column({open, blockers}), do: {open, blockers, nil}
  defp with_column({_open, _blockers, _column} = held), do: held

  defp count(id, title, cards) do
    closed = Enum.count(cards, fn {_card, held} -> not elem(held, 0) end)

    %{
      id: id,
      title: title,
      description: "",
      state: "open",
      url: "https://git.example.org/dendral/conductor/milestone/#{id}",
      open: map_size(cards) - closed,
      closed: closed,
      closed_at: nil
    }
  end

  # Each Card outside a milestone that one of its Cards waits on, with the title of its own milestone.
  defp other_blockers(members) do
    owner = for {title, held} <- members, {card, _} <- held, into: %{}, do: {card, title}

    for {_title, held} <- members,
        {_card, %{blockers: on}} <- held,
        blocker <- on,
        not Map.has_key?(held, blocker),
        into: %{},
        do: {blocker, %{title: "Card #{blocker}", milestone: owner[blocker]}}
  end

  # The open Cards on the Board, each with the key of its milestone; the test GitHost holds each one.
  defp board(members) do
    board =
      for {title, held} <- members,
          {card, %{open: true} = entry} <- held,
          into: %{},
          do: {card, %{title: entry.title, milestone: title, blockers: entry.blockers}}

    for card <- Map.keys(board), do: Fake.add_card(card)
    board
  end
end
