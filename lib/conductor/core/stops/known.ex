defmodule Conductor.Core.Stops.Known do
  @moduledoc """
  The last step of the Rules of `Conductor.Core.Stops` (conductor#491): it reads the Cause that the Rules give against
  what the StateKeeper knows of the Card's Facts, so no Stop says a false thing.

  - **A finished Command is a Fact.** When Conductor merged the Card's pull request (`merged?`), a Card in Review waits
    on nothing: the GitHost Sensor did not read the merge yet. So no `merge-not-run`, `owner-decision` or `no-reason`
    starts. A Card whose work is over gets `session-not-ended` only once the `stop_engineer` Command that asks its
    session to end is done (`ending?`): before that, Conductor still ends the session.
  - **An unread Fact is unknown.** When the StateKeeper did not read a Fact yet, the Fact is `:unknown`: the Build
    queue before the first one after a start (`waiting?`), or the required checks of an older commit than the pull
    request's head (`unreported`). A Card with an unknown Fact never gets `no-reason`, which says that the Card waits on
    nothing known: the Cause is `:unknown`, and `Conductor.Core.Stops.changes/3` keeps the open Stop and starts none.

  - **An Engineer's own background job is no person's decision** (`job/2`, conductor#492). An idle Engineer whose
    background job still runs waits on that job: its Card gets no `owner-decision` and no `no-reason` Stop.
  - **No Card state falls to `no-reason`** (`named/2`, conductor#492). A Card that no Rule names waits on Conductor's
    next Command: it has no Stop within the acting budget, and `conductor-error` past it.

  The functions are pure and small, so Lynx translates them, and Lean proves its laws for every input
  (`test/laws/support/stops_laws.ex`).
  """

  @typedoc """
  The fields of a Stop view (`t:Conductor.Core.Stops.view/0`) that this step reads: the Stage, whether Conductor merged
  the pull request, whether the `stop_engineer` Command is done, whether the Build queue holds the Card, and the
  required checks with no status.
  """
  @type view :: %{
          optional(:stage) => atom() | nil,
          optional(:merged?) => boolean(),
          optional(:ending?) => boolean(),
          optional(:waiting?) => boolean() | :unknown,
          optional(:unreported) => map() | :unknown | nil,
          optional(atom()) => term()
        }

  @doc """
  The Cause that a Stop of the Card of `view` starts with, from `cause`, the Cause of the Rules: nil for no Stop, and
  `:unknown` when an unread Fact hides what the Card waits on.
  """
  @spec cause(String.t() | nil, view()) :: String.t() | nil | :unknown
  def cause("session-not-ended", %{ending?: true}), do: "session-not-ended"
  def cause("session-not-ended", _view), do: nil

  def cause(cause, %{stage: :review, merged?: true})
      when cause in ["merge-not-run", "owner-decision", "no-reason"],
      do: nil

  def cause("no-reason", %{waiting?: :unknown}), do: :unknown
  def cause("no-reason", %{unreported: :unknown}), do: :unknown
  def cause(cause, _view), do: cause

  @doc """
  The Cause of an idle Engineer's Card from `cause`, the Cause of the Rules, when `jobs?` tells whether a background
  job of the Engineer still runs: nil in place of `owner-decision` and `no-reason` while it runs (conductor#492).
  """
  @spec job(String.t() | nil, boolean()) :: String.t() | nil
  def job("owner-decision", true), do: nil
  def job("no-reason", true), do: nil
  def job(cause, _jobs?), do: cause

  @doc """
  The Cause of a Card from `cause` once the unread Facts are read (`cause/2`), when `over?` tells whether the acting
  budget passed: a `no-reason` Card waits on Conductor's next Command, so it has no Stop within the budget, and
  `conductor-error` past it (conductor#492). Each other Cause stays.
  """
  @spec named(String.t() | nil | :unknown, boolean()) :: String.t() | nil | :unknown
  def named("no-reason", false), do: nil
  def named("no-reason", _over?), do: "conductor-error"
  def named(cause, _over?), do: cause
end
