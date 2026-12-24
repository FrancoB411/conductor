defmodule Conductor.Core.Facts.Unanswered do
  @moduledoc """
  A Fact of a Card (conductor#696): the Comments of the Owner and the TechLead that the Card's Engineer has not
  answered. The Engineer answers a Comment when it ends the turn that read it, with a push or with none. The Check
  `CommentAnswered` reads the Fact, so Conductor merges no pull request ahead of a Comment that asks for one more push.

  - `untold`: the key of each Comment that Conductor has not typed into the Engineer's session yet.
  - `told`: the key of each Comment that the Engineer reads in its current or its next turn.
  - `engineer?`: whether the Card's Engineer runs. It is true until an `Engineers` Fact says no, so a restart of
    Conductor never merges on a state that no Sensor read.

  A key is the key of the Comment's notice (`Conductor.Core.Notices`), so a Comment counts exactly when Conductor tells
  the Engineer of it: a Comment of Conductor, of an Engineer or of a review never counts. A Card with no unanswered
  Comment has no `:unanswered` key in its Facts (`Conductor.Core.Facts.put/2`).

  The StateKeeper gives each step of the Fact:

  1. `arrived/4`: a new Comment is `untold`. With no running Engineer it is `told`: the next start reads the Card.
  2. `ran/2`: a `notify_engineer` that is done moves its Comment to `told`. The new session of a `restart_engineer` reads
     the whole Card, so each Comment is `told`. A `start_engineer` says only that the Engineer runs: it is done too when
     the session ran already.
  3. `turn_ended/1`: the end of a turn (`Stop`) answers each `told` Comment. A turn that ends on an API error
     (`StopFailure`) answers none (conductor#746).
  4. `engineer/2`: an `Engineers` Fact says whether the Engineer runs.

  After a restart of Conductor, `of_jobs/3` rebuilds the Fact from the job queue, which holds each notice, and from the
  saved state of the session. A Comment that came while Conductor was down has no notice, so it does not count, as
  before (`Conductor.Core.Notices`).

  A notice that Oban discards after its 3 tries leaves its Comment `untold`, before and after a restart: no turn read it.
  A new session of the Engineer, or the end of the Engineer, ends that wait.
  """

  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Notices

  @type t :: %__MODULE__{
          card: String.t(),
          untold: [String.t()],
          told: [String.t()],
          engineer?: boolean()
        }

  @typedoc """
  One kept `notify_engineer` job: its fingerprint, whether it has still to be typed (`:waiting`) or ran, and the time of its last run in Unix
  seconds, by the Clock (nil for a job of an older release).
  """
  @type job :: %{fingerprint: String.t(), state: :waiting | :ran, at: integer() | nil}

  @enforce_keys [:card]
  defstruct [:card, untold: [], told: [], engineer?: true]

  @doc """
  The new Fact of a Card with `facts` and `walk` when the `Comments` Fact `comments` comes: `[]` for no new Comment, or
  for a Card whose Engineer has no pull request to answer for, in Draft or Done. `engineer?` tells whether the Engineer
  runs, or is nil for unknown.
  """
  @spec arrived(map(), map() | nil, %{required(:card) => String.t()}, boolean() | nil) :: [t()]
  def arrived(facts, %{stage: stage}, %{card: card} = comments, engineer?)
      when stage in [:build, :review] do
    notices = Notices.of(card, facts, Map.put(facts, :comments, comments), :build)

    case for(notice <- notices, do: notice.key) do
      [] -> []
      keys -> [add(facts[:unanswered] || %__MODULE__{card: card}, keys, engineer? != false)]
    end
  end

  def arrived(_facts, _walk, _comments, _engineer?), do: []

  defp add(fact, keys, true), do: %{fact | untold: fact.untold ++ keys, engineer?: true}
  defp add(fact, keys, false), do: tell_all(%{fact | untold: fact.untold ++ keys}, false)

  @doc "The Fact after `run`, one run of a Command of its Card, as ObanUniqueJob writes it into the Action log."
  @spec ran(t(), %{
          required(:command) => String.t(),
          required(:result) => String.t(),
          optional(atom()) => term()
        }) :: t()
  def ran(fact, %{command: "notify_engineer", result: "done", fingerprint: fingerprint}) do
    {told, untold} = Enum.split_with(fact.untold, &(fingerprint == fact.card <> ":input:" <> &1))
    %{fact | untold: untold, told: fact.told ++ told}
  end

  def ran(fact, %{command: "restart_engineer", result: "done"}), do: tell_all(fact, true)
  def ran(fact, %{command: "start_engineer", result: "done"}), do: %{fact | engineer?: true}

  def ran(fact, _run), do: fact

  @doc "The Fact after the Engineer ended a turn: each Comment that the turn read is answered."
  @spec turn_ended(t()) :: t()
  def turn_ended(fact), do: %{fact | told: []}

  @doc "The Fact after an `Engineers` Fact says whether the Card's Engineer runs."
  @spec engineer(t(), boolean()) :: t()
  def engineer(fact, true), do: %{fact | engineer?: true}
  def engineer(fact, false), do: tell_all(fact, false)

  # The next start of the Engineer reads each Comment on the Card, so its first turn answers them all.
  defp tell_all(fact, engineer?),
    do: %{fact | untold: [], told: fact.told ++ fact.untold, engineer?: engineer?}

  @doc """
  The Fact of `card` after a restart of Conductor, from `jobs`, its kept `notify_engineer` jobs, and `session`, the
  saved state of its Engineer's session or nil: `[]` when each Comment is answered. A Comment of a job that ran is
  answered when the session ended a turn with a `Stop` after that run.
  """
  @spec of_jobs(String.t(), [job()], Engineer.t() | nil) :: [t()]
  def of_jobs(card, jobs, session) do
    of_comments =
      for %{fingerprint: fingerprint} = job <- jobs,
          ["", "comment:" <> _id = key] <- [String.split(fingerprint, card <> ":input:")],
          do: Map.put(job, :key, key)

    fact = %__MODULE__{
      card: card,
      untold: for(%{state: :waiting, key: key} <- of_comments, do: key),
      told:
        for(%{state: :ran, key: key, at: at} <- of_comments, not answered?(at, session), do: key)
    }

    if fact.untold == [] and fact.told == [], do: [], else: [fact]
  end

  # True when the session ended a turn with a `Stop` after the run at `at`: an API error answers nothing, though
  # Conductor may then type into the session (conductor#746). A job of an older release names no time, so it holds no
  # merge.
  defp answered?(nil, _session), do: true

  defp answered?(at, %Engineer{hook: "Stop", at: ended}), do: DateTime.to_unix(ended) > at
  defp answered?(_at, _session), do: false
end
