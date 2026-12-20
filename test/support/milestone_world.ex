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
          | {pos_integer(), String.t(), map(), DateTime.t()}

  @doc """
  Records the Dependencies Fact of `milestones`. Each open Card is on the Board in Draft, with the key of its milestone,
  and the test GitHost holds it.
  """
  @spec record([milestone()]) :: :ok
  def record(milestones) do
    members = Map.new(milestones, &{elem(&1, 1), members(elem(&1, 2))})
    counts = Map.new(milestones, &{elem(&1, 1), count(&1)})
    roadmap = counts[milestones |> hd() |> elem(1)]

    fact = %Dependencies{
      cards: %{},
      milestone: roadmap,
      board: board(members),
      milestones: counts
    }

    :ok = StateKeeper.update(%{fact | members: members, other_blockers: other_blockers(members)})
  end

  @doc """
  The milestones of a roadmap at full size (conductor#603): 12 open milestones and 30 shipped ones, closed one a day
  before `t0`, each of 5 Cards.
  """
  @spec full_size(DateTime.t()) :: [milestone()]
  def full_size(t0) do
    open =
      for m <- 1..12,
          do:
            {m, "Open milestone #{m}",
             Map.new(1..5, &{"conductor##{60_000 + m * 10 + &1}", {true, []}})}

    shipped =
      for m <- 1..30,
          do:
            {100 + m, "Shipped milestone #{m}",
             Map.new(1..5, &{"conductor##{61_000 + m * 10 + &1}", {false, []}}),
             DateTime.add(t0, -m * 86_400)}

    open ++ shipped
  end

  defp members(cards),
    do:
      Map.new(cards, fn {card, held} ->
        {open, blockers, column} = with_column(held)
        {card, %{title: "Card #{card}", open: open, blockers: blockers, column: column}}
      end)

  defp with_column({open, blockers}), do: {open, blockers, nil}
  defp with_column({_open, _blockers, _column} = held), do: held

  # A closed milestone, with the time of its close (conductor#603: the Shipped panel at full size).
  defp count({id, title, cards, closed_at}),
    do: %{count({id, title, cards}) | state: "closed", closed_at: closed_at}

  defp count({id, title, cards}) do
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
