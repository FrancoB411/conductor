defmodule Conductor.Core.Events.BuildQueue do
  @moduledoc """
  The Event the StateKeeper publishes at each `Engineers` Fact (conductor#203; guides/architecture/card-lifecycle.md,
  "Which Card is next for an Engineer"): the Cards in Build that wait for an Engineer, the top Card of the Build column first,
  how many Engineers run, and the Engineer limit that the Owner saved. A Card waits when its Stage is Build, its work
  is not over (`Conductor.Core.Work.over/2`, conductor#741), no Engineer runs on it, and no start or
  restart of its Engineer waits or ran since the newest `Engineers` Fact. So a Card whose Engineer ended while its work goes on waits again (conductor#654). From it the CommandPicker picks the start of the
  Engineer of each top waiting Card while fewer Engineers than the limit run (`Conductor.Core.CommandPicker.admit/1`).

  `ends` names the session that each waiting Card's start follows (`ended/1`), so the CommandPicker starts the
  Engineer once for each end. `dying` holds each Card in Build whose Engineer keeps dying soon after its start
  (`waiting/3`): it waits in no queue, and its Stop `engineer-keeps-dying` asks the TechLead.

  `card_texts` holds the Card text and the Epic of each waiting Card, from its Facts
  (`Conductor.Core.Facts.card_text_and_epic/1`, conductor#526): `CommandPicker.with_card_text/2` puts them into the
  start of its Engineer, so the first prompt holds the text that the Checks passed, and StartEngineer reads no Card and
  no milestone from the GitHost.

  `merging` is the merge queue (conductor#548; card-lifecycle.md, "Which Card merges next"): one entry for each repo
  with a green Card behind master that needs a second CI run (conductor#777). Its `order` holds each Card whose walk stops at MasterCurrent, with the newest commit
  of its pull request and the newest commit of master that its branch lacks, in the Board order of the Build column, the top Card first. `held` is true while another Card of
  the repo holds its turn: Conductor updated its branch, and its new commit is not merged yet. From it the CommandPicker
  picks one `update_branch` for each repo that no Card holds, for the head of its order. Each other Card of the order
  waits its turn, with a Stop that names its place (`merge-waiting`).

  The repo of a Card is the part of its name before `#` (`merging/3`). A Card holds its repo's turn when ObanUniqueJob
  keeps an `update_branch` of it, its pull request is open and not behind master, its CI is not red, and its walk does
  not stop where the Card waits on a person or its Engineer: an irreversible Card that waits on the Owner
  (`Reversible`), a Comment that its Engineer has not answered (`CommentAnswered`, conductor#696), a failed code review (`ReviewNotFailed`), or a review that spent its fix tries. So the Card in its
  turn keeps it while CI runs on its new commit and until its merge, and gives it up when CI fails, when master moves
  again, or when it merges.
  """

  alias Conductor.Core.Facts
  alias Conductor.Core.Lifecycle.Checks.CommentAnswered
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

  @typedoc """
  One kept start of a Card's Engineer (`ObanUniqueJob.Remover.starts/0`, conductor#654): the id of its job, its
  Command (`start_engineer`, or the TechLead's `restart_engineer`), whether it waits or ran, the time Conductor queued
  it, and the time it ran.
  """
  @type start :: %{
          required(:id) => pos_integer(),
          required(:command) => String.t(),
          required(:state) => :waiting | :ran,
          required(:queued_at) => DateTime.t(),
          required(:ran_at) => DateTime.t() | nil
        }

  @type t :: %__MODULE__{
          waiting: [String.t()],
          running: non_neg_integer(),
          limit: pos_integer(),
          merging: [repo()],
          card_texts: %{String.t() => Facts.card_text_and_epic()},
          ends: %{String.t() => String.t()},
          dying: [String.t()]
        }

  @enforce_keys [:waiting, :running, :limit]
  defstruct [:waiting, :running, :limit, merging: [], card_texts: %{}, ends: %{}, dying: []]

  # The crash bound (conductor#654): after this many ends of a session, each within `@quick` seconds of its start,
  # Conductor starts the Engineer no more, and the TechLead decides.
  @ends 3
  @quick 1800

  @doc """
  The session of a waiting Card that ended (conductor#654): the job id of its newest start that ran, or nil for a Card
  whose Engineer never started. Each start of a Card names the session that it follows, so Conductor starts the Engineer
  once for each end, and ObanUniqueJob drops the repeats of the later passes.

      iex> Conductor.Core.Events.BuildQueue.ended([
      ...>   %{id: 4, command: "start_engineer", state: :ran, queued_at: ~U[2026-12-21 06:00:00Z], ran_at: ~U[2026-12-21 06:00:01Z]},
      ...>   %{id: 9, command: "restart_engineer", state: :ran, queued_at: ~U[2026-12-21 07:00:00Z], ran_at: ~U[2026-12-21 07:00:01Z]}
      ...> ])
      9
  """
  @spec ended([start()]) :: pos_integer() | nil
  def ended(starts) do
    case for(%{state: :ran, id: id} <- starts, do: id) do
      [] -> nil
      ran -> Enum.max(ran)
    end
  end

  @doc """
  The Cards of `free`, the Cards in Build with no running Engineer in Board order, sorted by their starts (conductor#654):
  `waiting`, those that wait for an Engineer, with the session that each start follows (`ends`), and `dying`, those
  whose Engineer keeps dying. A Card waits when none of its starts ran, or when the session of its newest
  start ran: its job id is in `live`, as an `Engineers` Fact named it. A start whose session no Fact named yet still
  starts: its Card waits on it, and gets `engineer-not-started` past the start budget (conductor#472).

      iex> start = %{command: "start_engineer", state: :ran, queued_at: ~U[2026-12-21 06:00:00Z], ran_at: ~U[2026-12-21 06:00:01Z]}
      iex> Conductor.Core.Events.BuildQueue.waiting(
      ...>   ["c#1", "c#2", "c#3"],
      ...>   %{"c#2" => [Map.put(start, :id, 7)], "c#3" => [Map.put(start, :id, 8)]},
      ...>   MapSet.new([7])
      ...> )
      %{waiting: ["c#1", "c#2"], ends: %{"c#2" => "7"}, dying: []}
  """
  @spec waiting([String.t()], %{String.t() => [start()]}, MapSet.t(pos_integer())) :: %{
          waiting: [String.t()],
          ends: %{String.t() => String.t()},
          dying: [String.t()]
        }
  def waiting(free, starts, live) do
    {dying, waiting} =
      free
      |> Enum.filter(&ended?(starts[&1] || [], live))
      |> Enum.split_with(&dying?(starts[&1] || []))

    ends =
      for card <- waiting,
          id <- [ended(starts[card] || [])],
          id,
          into: %{},
          do: {card, "#{id}"}

    %{waiting: waiting, ends: ends, dying: dying}
  end

  # True when the newest session of a Card ran and ended, or none started.
  defp ended?(starts, live) do
    case ended(starts) do
      nil -> true
      id -> MapSet.member?(live, id)
    end
  end

  # True when the Engineer of a Card keeps dying (conductor#654): the sessions of its newest `@ends` + 1 starts that
  # ran all came from Conductor's `start_engineer`, and each of the first `@ends` ended within `@quick` seconds of its
  # start. The next start came within that time, and a start comes only after the end of the session before it. Then
  # the Card gets no new start: it would take a place of the Engineer limit again and again. A restart by the TechLead
  # is no such end, so it begins the count again.
  defp dying?(starts) do
    newest =
      starts
      |> Enum.filter(&(&1.state == :ran))
      |> Enum.sort_by(& &1.id)
      |> Enum.take(-(@ends + 1))

    length(newest) == @ends + 1 and Enum.all?(newest, &(&1.command == "start_engineer")) and
      quick?(newest)
  end

  # True when each session of `starts` but the newest ended within `@quick` seconds of its start.
  defp quick?(starts),
    do:
      starts
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.all?(fn [start, next] -> DateTime.diff(next.queued_at, start.ran_at) <= @quick end)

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
       do: not waits?(walk[:check]) and not review_spent?(facts)

  defp holds?(_entry), do: false

  # True when a walk that stops at the Check waits on a person or on the Engineer.
  defp waits?(check) when check in [CommentAnswered, Reversible, ReviewNotFailed], do: true
  defp waits?(_check), do: false

  # The code review of the newest commit spent its fix tries: the Card waits on the Owner (conductor#165).
  defp review_spent?(%{
         code_review: %{commit: head, verdict: "stop"},
         pull_request: %{head: head}
       }),
       do: true

  defp review_spent?(_facts), do: false
end
