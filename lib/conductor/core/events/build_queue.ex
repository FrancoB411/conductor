defmodule Conductor.Core.Events.BuildQueue do
  @moduledoc """
  The Event the StateKeeper publishes at each `Engineers` Fact (conductor#203; guides/architecture/card-lifecycle.md,
  "Which Card gets an Engineer"): the Cards in Build that wait for an Engineer, the top Card of the Build column first,
  how many Engineers run, and the Engineer limit that the Owner saved. A Card waits when its Stage is Build, no Engineer
  runs on it, and Conductor has not started one for it yet. From it the CommandPicker picks the start of the Engineer of
  each top waiting Card while fewer Engineers than the limit run (`Conductor.Core.CommandPicker.admit/1`).

  `card_texts` holds the Card text and the Epic of each waiting Card, from its Facts
  (`Conductor.Core.Facts.card_text_and_epic/1`, conductor#526): `CommandPicker.with_card_text/2` puts them into the
  start of its Engineer, so the first prompt holds the text that the Checks passed, and StartEngineer reads no Card and
  no milestone from the GitHost.

  `starting` holds each Card in Build whose Engineer Conductor starts, but that no `Engineers` Fact names yet: its start
  waits or runs in ObanUniqueJob, or ran after the newest `Engineers` Fact (conductor#472). Such a Card has no Stop
  while its Engineer starts (`Conductor.Core.Stops`).

  `merging` is the merge queue (conductor#548; card-lifecycle.md, "Which Card merges next"): one entry for each repo
  with a green Card behind master. Its `order` holds each Card whose walk stops at MasterCurrent, with the newest commit
  of its pull request and the newest commit of master that its branch lacks, in the Board order of the Build column, the top Card first. `held` is true while another Card of
  the repo holds its turn: Conductor updated its branch, and its new commit is not merged yet. From it the CommandPicker
  picks one `update_branch` for each repo that no Card holds, for the head of its order. Each other Card of the order
  waits its turn, with a Stop that names its place (`merge-waiting`).

  The repo of a Card is the part of its name before `#` (`merging/3`). A Card holds its repo's turn when ObanUniqueJob
  keeps an `update_branch` of it, its pull request is open and not behind master, its CI is not red, and its walk does
  not stop where the Card waits on a person or its Engineer: an irreversible Card that waits on the Owner
  (`Reversible`), a failed code review (`ReviewNotFailed`), or a review that spent its fix tries. So the Card in its
  turn keeps it while CI runs on its new commit and until its merge, and gives it up when CI fails, when master moves
  again, or when it merges.
  """

  alias Conductor.Core.Facts
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed

  @typedoc """
  One green Card behind master: its name, the newest commit of its pull request, and the newest commit of master that
  its branch lacks (conductor#574), which its update names.
  """
  @type queued :: %{card: String.t(), head: String.t(), master: String.t()}

  @typedoc "The merge queue of one repo: its name, its Cards in their order, and whether a Card holds its turn."
  @type repo :: %{repo: String.t(), order: [queued()], held: boolean()}

  @type t :: %__MODULE__{
          waiting: [String.t()],
          running: non_neg_integer(),
          limit: pos_integer(),
          starting: [String.t()],
          merging: [repo()],
          card_texts: %{String.t() => Facts.card_text_and_epic()}
        }

  @enforce_keys [:waiting, :running, :limit]
  defstruct [:waiting, :running, :limit, starting: [], merging: [], card_texts: %{}]

  @doc """
  The Card text and the Epic of each Card of `waiting`, from its Facts in `cards`, the StateKeeper's Cards
  (`Facts.card_text_and_epic/1`, conductor#526).
  """
  @spec card_texts(%{String.t() => map()}, [String.t()]) :: %{
          String.t() => Facts.card_text_and_epic()
        }
  def card_texts(cards, waiting),
    do:
      Map.new(waiting, fn card ->
        {card, Facts.card_text_and_epic(get_in(cards, [card, :facts]) || %{})}
      end)

  @doc """
  The count of the Cards ahead of each Card that waits its turn in `merging` (conductor#548): the Cards before it in
  the order of its repo, and the Card that holds the repo's turn. The head of an order that no Card holds has none
  ahead: Conductor updates its branch, so it is not in the map.

      iex> Conductor.Core.Events.BuildQueue.ahead([
      ...>   %{repo: "c", held: true, order: [%{card: "c#1", head: "a"}, %{card: "c#2", head: "b"}]},
      ...>   %{repo: "d", held: false, order: [%{card: "d#1", head: "a"}, %{card: "d#2", head: "b"}]}
      ...> ])
      %{"c#1" => 1, "c#2" => 2, "d#2" => 1}
  """
  @spec ahead([repo()]) :: %{String.t() => pos_integer()}
  def ahead(merging) do
    for %{order: order, held: held} <- merging,
        {%{card: card}, place} <- Enum.with_index(order, if(held, do: 1, else: 0)),
        place > 0,
        into: %{},
        do: {card, place}
  end

  @doc """
  The count of the Cards ahead of each Card of `waiting`, the build queue, the top Card of the Build column first
  (conductor#575): the CommandPicker starts the Engineers of `waiting` in this order.

      iex> Conductor.Core.Events.BuildQueue.places(["c#3", "c#1", "c#2"])
      %{"c#3" => 0, "c#1" => 1, "c#2" => 2}
  """
  @spec places([String.t()]) :: %{String.t() => non_neg_integer()}
  def places(waiting), do: waiting |> Enum.with_index() |> Map.new()

  @doc """
  The merge queue of each repo (conductor#548): the Cards whose walk in `cards` stops at MasterCurrent, by repo, each
  with the newest commit of its pull request, and whether a Card of the repo holds its turn, from `updates`, the kept
  `update_branch` of each Card. A Card of the `Review` column comes first, by name: it was next to merge when master
  moved under it, and the Build order never names it, so it would wait for ever. The Cards of `order`, the Board order
  of the Build column, come next. The repos come in the order of their top Card.
  """
  @spec merging(%{String.t() => map()}, [String.t()], %{String.t() => :waiting | :ran}) ::
          [repo()]
  def merging(cards, order, updates) do
    queued = queued(cards, order)
    held = held(cards, updates)

    for repo <- Enum.uniq(for %{card: card} <- queued, do: repo(card)),
        do: %{repo: repo, order: of_repo(queued, repo), held: repo in held}
  end

  # Each Card whose walk stops at MasterCurrent, with the newest commit of its pull request: those of the Review column
  # first, then those of `order`.
  defp queued(cards, order) do
    in_review = for {card, %{facts: %{column: "Review"}}} <- Enum.sort(cards), do: card

    for card <- in_review ++ order,
        %{walk: %{check: MasterCurrent}, facts: %{pull_request: %{head: head, behind: master}}} <-
          [cards[card]],
        is_binary(head),
        do: %{card: card, head: head, master: master}
  end

  # The repos whose turn a Card holds.
  defp held(cards, updates),
    do: for({card, _state} <- updates, holds?(cards[card]), uniq: true, do: repo(card))

  defp of_repo(queued, repo),
    do: for(%{card: card} = entry <- queued, repo(card) == repo, do: entry)

  # The repo of a Card: the part of its name before `#`.
  defp repo(card), do: card |> String.split("#", parts: 2) |> hd()

  # True when the Card holds its repo's turn: Conductor updated its branch, its open pull request has the newest
  # master and no red CI, and it waits on no person and not on its Engineer.
  defp holds?(%{
         walk: %{stage: stage} = walk,
         facts: %{pull_request: %{number: number, merged: false, behind: nil, ci: ci}} = facts
       })
       when stage in [:build, :review] and is_integer(number) and ci not in ["failure", "error"],
       do: walk[:check] not in [Reversible, ReviewNotFailed] and not review_spent?(facts)

  defp holds?(_entry), do: false

  # The code review of the newest commit spent its fix tries: the Card waits on the Owner (conductor#165).
  defp review_spent?(%{
         code_review: %{commit: head, verdict: "stop"},
         pull_request: %{head: head}
       }),
       do: true

  defp review_spent?(_facts), do: false
end
