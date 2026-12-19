defmodule Conductor.Runtime.StateKeeper.StopView do
  @moduledoc """
  The helper of `StateKeeper.StopRecorder` that reads what the Stops need, and gives no write of the `stops` table
  (conductor#53, conductor#222). Only the StopRecorder calls it.

  - `known/3`: at a Clock Fact, the open Stops, the Cards whose failed Command Oban runs again or stopped, and the
    Command in flight of each Card and the end of its newest ended Stop (conductor#492).
  - `of/2`: the view of one Card that `Conductor.Core.Stops` takes, from what the StateKeeper knows. It holds the
    refusal of the AI Coding Tool's guard that the Card's Engineer is stuck on, when a line of the Card names its call
    (`Conductor.Core.Refusals.named/2`, conductor#512).
  - `to_do/4` and `put_read/2`: the to-do list of a Role (`Conductor.Core.ToDo`), with the reads of each pull Sensor.
  - `keep_done/3`, `seen_running/2` and `still_done/3`: the results of Conductor's own Commands that no Sensor read
    yet (conductor#491).
  - `keep_acted/3` and `still_acted/2`: the newest Command that moves each open Card (conductor#496).

  A read that fails gives `:error`; the helper of the table logs it, and the next Clock Fact tries again.
  """

  alias Conductor.Core.CommandResults
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.FailedCommands
  alias Conductor.Core.Refusals
  alias Conductor.Core.ToDo
  alias Conductor.Core.Work
  alias Conductor.Runtime.StateKeeper.StopTable

  @typedoc "What the StateKeeper knows at a Clock Fact, for the view of each Card."
  @type known :: %{
          cards: map(),
          engineers: map(),
          green: map(),
          unreported: map(),
          merge_budget: pos_integer(),
          errors: %{binary() => FailedCommands.t()},
          acting: %{binary() => %{command: binary(), since: DateTime.t()}},
          ended: %{binary() => DateTime.t()},
          waiting: [binary()] | :unknown,
          queued: %{binary() => pos_integer()},
          starting: %{binary() => DateTime.t()},
          done: %{binary() => done()},
          acted: %{binary() => acted()},
          known_from: DateTime.t() | nil
        }

  @typedoc """
  The results of Conductor's own Commands of one Card that no Sensor read yet (conductor#491): the head that Conductor
  merged, and the ask of `stop_engineer` to end the Card's session: `:asked`, then `true` once an `Engineers` Fact
  after the ask still finds the session.
  """
  @type done :: %{
          optional(:merged) => binary(),
          optional(:ending) => :asked | true
        }

  @typedoc """
  The newest run of a Command that moves a Card (`StateKeeper.StopTable.acting_run?/2`, conductor#496): its name,
  the time of the Clock Fact before it, and whether it is done.
  """
  @type acted :: %{command: binary(), at: DateTime.t(), done?: boolean()}

  @typedoc "The `Column` Fact that a move or a put in Draft gives (`Conductor.Core.CommandResults`)."
  @type column :: CommandResults.result()

  @doc """
  Keeps the result of `action`, one run of a Command at `at`, in `done`, the results of Conductor's own Commands by
  Card (`Conductor.Core.CommandResults`, conductor#491): the head of a merge, the ask to end the session, which a new
  session ends. Gives `done` and each `Column` Fact of the run, for the StateKeeper to put.
  """
  @spec keep_done(%{binary() => done()}, CommandResults.run(), DateTime.t() | nil) ::
          {%{binary() => done()}, [column()]}
  def keep_done(done, %{card: card} = action, at) do
    results = CommandResults.of(action)

    kept =
      for result <- results,
          reduce: Map.get(done, card, %{}),
          do: (kept -> keep(kept, result, at))

    done = if kept == %{}, do: Map.delete(done, card), else: Map.put(done, card, kept)
    {done, for(%{column: _column} = column <- results, do: column)}
  end

  defp keep(kept, {:merged, head}, _at), do: Map.put(kept, :merged, head)
  defp keep(kept, :ending, _at), do: Map.put(kept, :ending, :asked)
  defp keep(kept, :started, _at), do: Map.delete(kept, :ending)
  defp keep(kept, _column, _at), do: kept

  @doc """
  Marks each ask to end a session in `done` that the `Engineers` Fact `engineers` still finds running, after the ask
  (conductor#491): then the session did not end, and the Stops give `session-not-ended`. An ask whose session the
  Fact does not find is done.
  """
  @spec seen_running(%{binary() => done()}, list()) :: %{binary() => done()}
  def seen_running(done, engineers) do
    running = for engineer <- engineers, do: engineer.card

    for {card, kept} <- done,
        kept = seen(kept, card in running),
        kept != %{},
        into: %{},
        do: {card, kept}
  end

  defp seen(%{ending: _ending} = kept, true), do: Map.put(kept, :ending, true)
  defp seen(kept, false), do: Map.delete(kept, :ending)
  defp seen(kept, _running?), do: kept

  @doc """
  The results of `done` that still say something that no Sensor read (conductor#491): a merge while the walk of its
  Card in `cards` stays in Review, and an ask to end a session while an Engineer of `engineers` runs on its Card. So
  `done` holds only the Cards on which a Sensor did not catch up yet.
  """
  @spec still_done(%{binary() => done()}, map(), map()) :: %{binary() => done()}
  def still_done(done, cards, engineers) do
    for {card, kept} <- done,
        kept = Map.reject(kept, &read?(&1, get_in(cards, [card, :walk]), engineers[card])),
        kept != %{},
        into: %{},
        do: {card, kept}
  end

  defp read?({:merged, _head}, walk, _engineer), do: not match?(%{stage: :review}, walk)
  defp read?({:ending, _ending}, _walk, engineer), do: engineer == nil

  @doc """
  Keeps `action`, one run of a Command at `at`, as the newest Command of its Card in `acted` (conductor#496), when the
  Command moves a Card (`StateKeeper.StopTable.acting_run?/2`), whatever its result. A run before the first Clock
  Fact has no time, so it keeps nothing.
  """
  @spec keep_acted(%{binary() => acted()}, CommandResults.run(), DateTime.t() | nil) ::
          %{binary() => acted()}
  def keep_acted(
        acted,
        %{card: card, command: command, result: result} = action,
        %DateTime{} = at
      ) do
    if StopTable.acting_run?(command, Map.get(action, :args, %{})),
      do: Map.put(acted, card, %{command: command, at: at, done?: done?(result)}),
      else: acted
  end

  def keep_acted(acted, _action, nil), do: acted

  defp done?("done" <> _what), do: true
  defp done?(_result), do: false

  @doc """
  The newest Commands of `acted` whose Card's work goes on in `cards`, the StateKeeper's Cards
  (`Conductor.Core.Work.over/2`): a Card whose work is over, or that the StateKeeper does not hold, waits on no
  Command. So `acted` holds at most one entry for each open Card.
  """
  @spec still_acted(%{binary() => acted()}, map()) :: %{binary() => acted()}
  def still_acted(acted, cards),
    do:
      Map.filter(acted, fn {card, _acted} ->
        Work.over(get_in(cards, [card, :facts]), get_in(cards, [card, :walk])) == nil
      end)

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
  holds, `times.waiting` (conductor#359; `:unknown` before the first one, conductor#491), and the count of the Cards
  ahead of each Card in the merge queue of its repo, `times.queued` (conductor#548), and the time since each
  Engineer starts with no hook yet, `times.starting` (conductor#472), and the results of Conductor's own Commands by
  Card, `times.done` (conductor#491), and the newest Command that moves each Card, `times.acted`, and the time of the
  StateKeeper's first Clock Fact, `times.known_from` (conductor#496). It reads the Command in flight of each Card and the end of its newest ended Stop
  (`StateKeeper.StopTable`, conductor#492).
  """
  @spec known(map(), map(), %{
          green: map(),
          unreported: map(),
          merge_budget: pos_integer(),
          waiting: [binary()] | :unknown,
          starting: %{binary() => DateTime.t()},
          done: %{binary() => done()},
          acted: %{binary() => acted()},
          known_from: DateTime.t() | nil
        }) ::
          {:ok, %{binary() => StopTable.stop()}, known()} | :error
  def known(cards, engineers, times) do
    with {:ok, open} <- StopTable.open(),
         {:ok, errors} <- StopTable.failed_cards(),
         {:ok, acting} <- StopTable.acting(),
         {:ok, ended} <- StopTable.ended() do
      read = %{errors: errors, acting: acting, ended: ended}
      {:ok, open, known_of(cards, engineers, times, read)}
    end
  end

  # What the StateKeeper knows: its Cards and Engineers, the times of the StopRecorder, and the reads of the tables.
  defp known_of(cards, engineers, times, read),
    do:
      Map.merge(read, %{
        cards: cards,
        engineers: engineers,
        green: times.green,
        unreported: times.unreported,
        merge_budget: times.merge_budget,
        waiting: times.waiting,
        queued: Map.get(times, :queued, %{}),
        starting: times.starting,
        done: times.done,
        acted: times.acted,
        known_from: times.known_from
      })

  @doc """
  What the StateKeeper knows of `card` (`Conductor.Core.Stops.view/0`), from `known`. A Fact that the StateKeeper did
  not read yet is `:unknown` (conductor#491): `waiting?` before the first Build queue, `unreported` while the
  required checks name an older commit than the head of the Card's pull request, and `pull` for a Card with no pull
  request while the Engineer's newest hook came after the Card's newest read (`read_at`, conductor#542). The view also holds the Card's
  newest Command that moves it (`acted`) and the StateKeeper's first Clock Fact (`known_from`), from which the Rules
  time a Card that waits on Conductor's next Command (conductor#496).
  """
  @spec of(binary(), known()) :: map()
  def of(card, known) do
    pull_request = get_in(known.cards, [card, :facts, :pull_request])

    %{
      stage: get_in(known.cards, [card, :walk, :stage]),
      over: Work.over(get_in(known.cards, [card, :facts]), get_in(known.cards, [card, :walk])),
      ci: pull_request && pull_request.ci,
      pull: pull(pull_request, known.engineers[card], known.cards[card]),
      unlinked: unlinked(card, pull_request),
      engineer: known.engineers[card],
      green_since: known.green[card],
      irreversible?: irreversible?(get_in(known.cards, [card, :facts, :card])),
      merge_budget: known.merge_budget,
      conductor_error: failed_text(known.errors[card]),
      review_spent?: review_spent?(get_in(known.cards, [card, :facts])),
      spec: spec(get_in(known.cards, [card, :facts])),
      refused: refused(known.engineers[card], get_in(known.cards, [card, :facts, :card])),
      acting: known.acting[card],
      ended_at: known.ended[card],
      blockers: blockers(get_in(known.cards, [card, :facts])),
      starting: known.starting[card]
    }
    |> Map.merge(known_facts(card, known, pull_request))
  end

  # The number of the Card's pull request; nil for none; `:unknown` for none while the Engineer's newest hook came after
  # the GitHost Sensor's newest read of the Card, `read_at` (conductor#542): the Engineer may have opened one. Both are
  # times of a Clock Fact, so a read at the time of the hook counts.
  defp pull(%{number: number}, _engineer, _entry) when is_integer(number), do: number

  defp pull(_pull_request, %{at: %DateTime{} = at}, entry),
    do: if(read_since?(entry, at), do: nil, else: :unknown)

  defp pull(_pull_request, _engineer, _entry), do: nil

  defp read_since?(%{read_at: %DateTime{} = read_at}, at), do: not DateTime.before?(read_at, at)
  defp read_since?(_entry, _at), do: false

  # The Facts of the view that can be unknown, and those that Conductor's own Commands give (conductor#491).
  defp known_facts(card, known, pull_request) do
    done = Map.get(known.done, card, %{})
    entry = known.cards[card] || %{}

    %{
      unreported: unreported(entry[:walk][:stage], entry[:facts], known.unreported[card]),
      waiting?: waiting?(card, known.waiting),
      place: place(card, known.waiting),
      queued: Map.get(known, :queued, %{})[card],
      merged?: merged?(pull_request, done[:merged]),
      ending?: Map.get(done, :ending) == true,
      acted: Map.get(known, :acted, %{})[card],
      known_from: Map.get(known, :known_from)
    }
  end

  defp waiting?(_card, :unknown), do: :unknown
  defp waiting?(card, waiting), do: card in waiting

  # The count of the Cards ahead of `card` in the build queue, the list that starts the Engineers in its order; nil for
  # a Card that the queue does not hold (conductor#575).
  defp place(_card, :unknown), do: nil
  defp place(card, waiting), do: index(waiting, card, 0)

  defp index([card | _rest], card, at), do: at
  defp index([_other | rest], card, at), do: index(rest, card, at + 1)
  defp index([], _card, _at), do: nil

  # True when the Card's pull request is merged: the GitHost Sensor read it, or Conductor merged its head
  # (conductor#491).
  defp merged?(%{merged: true}, _head), do: true
  defp merged?(_pull_request, nil), do: false
  defp merged?(%{head: head}, merged), do: head == merged
  defp merged?(nil, _merged), do: true

  # True when the Card has the label that marks it irreversible: only the Owner merges it (conductor#94).
  defp irreversible?(%Card{labels: labels}), do: Card.irreversible?(labels)
  defp irreversible?(_card), do: false

  # The text of the failed Command of a Card that Oban runs again or stopped, for its `conductor-error` Stop
  # (conductor#284, conductor#309).
  defp failed_text(nil), do: nil
  defp failed_text(failed), do: FailedCommands.text(failed)

  @doc """
  The newest commit of the Card's pull request when a check that master requires has no status on it (conductor#122).
  Else nil. `StateKeeper.StopRecorder` keys the time since by this commit.

  It also gives nil while a job of the commit runs (conductor#527). A job that needs other jobs has no status until
  they end.
  """
  @spec unreported_commit(map()) :: binary() | nil
  def unreported_commit(%{
        required_checks: %{commit: head, required: required, reported: reported},
        pull_request: %{head: head, merged: false, ci: ci}
      })
      when is_binary(head) do
    if required -- reported == [] or ci == "pending", do: nil, else: head
  end

  def unreported_commit(_facts), do: nil

  # The open blockers of a Card that the Owner moved into Build or Review (conductor#122).
  defp blockers(%{column: column, blockers: blockers}) when column in ["Build", "Review"],
    do: blockers

  defp blockers(_facts), do: []

  # The required checks with no status on the newest commit, and the time that "No CI started after" passes for it
  # (conductor#122); nil when each one reported. The StopRecorder times the newest commit from the same Facts at the
  # same Clock Fact (`known/3`), so the timed commit is the newest one.
  # The required checks of a Card in Build that name an older commit than its pull request's head: the StateKeeper did
  # not read the checks of the head yet (conductor#491).
  defp unreported(
         :build,
         %{required_checks: %{commit: commit}, pull_request: %{head: head, merged: false}},
         nil
       )
       when is_binary(head) and commit != head,
       do: :unknown

  defp unreported(_stage, facts, timed), do: unreported(facts, timed)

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

  # The refusal of the guard that the Card's Engineer is stuck on, with the line of the Card that names its call; nil
  # when the Engineer is not stuck, or no line names the call (conductor#512).
  defp refused(%{refused: %{} = refusal}, %Card{body: body}), do: Refusals.named(refusal, body)

  defp refused(_engineer, _card), do: nil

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
