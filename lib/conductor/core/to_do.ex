defmodule Conductor.Core.ToDo do
  @moduledoc """
  One to-do list mechanism, filtered by Role (conductor#83). The function is pure: the StateKeeper reads the open Stops
  and the time of the last Clock Fact, and the to-do Query of the API serves the list.

  - **The Owner's list holds only Delays:** the open Stops that passed their time budget (`delayed_at`). Each Delay
    means that the Owner must act, or that Conductor has a bug. The oldest comes first.
  - **The TechLead's list holds the Waits under their budget:** the open Stops that are not Delays yet, so the TechLead
    can end them before they become Delays. The one with the least time left comes first; a Stop with no budget
    (`session-not-ended`, `spec-invalid`) comes last. Each item holds the text of its Stop, such as the rules that the
    text of a `spec-invalid` Card breaks (conductor#199).

  - **The TechLead's list also holds the last failed Deploy of Conductor** (conductor#213), first, while the
    failed-commit file names it (`Conductor.Core.Facts.DeployFailed`): one item with the commit, the failed step, the
    error and the end of the build log, each secret redacted (`Conductor.Core.Helpers.Redact`). The file names one
    commit, so the list holds one such item at most, however often Deploy reads master at that commit.

  A Card has at most one open Stop (a unique index of the `stops` table), so each list holds a Card once at most, and
  the Owner's list holds at most one Delay for each Card.
  """

  alias Conductor.Core.Facts.DeployFailed
  alias Conductor.Core.Helpers.Redact
  alias Conductor.Core.Stops

  @typedoc "The Role whose list to give."
  @type role :: :owner | :tech_lead

  @typedoc """
  One item of a list: the Card, the Cause of its Stop and its words, the text of the Stop (such as the refusal of the
  AI Coding Tool's guard and the Card's line, conductor#222; nil for none), the start of the Stop, the time it became
  a Delay (nil for a Wait), and the seconds left of its time budget (nil for no budget, below 0 for a Delay).
  """
  @type item :: %{
          card: String.t(),
          cause: String.t(),
          waits_on: String.t(),
          text: String.t() | nil,
          since: DateTime.t(),
          delayed_at: DateTime.t() | nil,
          time_left: integer() | nil
        }

  @typedoc """
  The item of a failed Deploy: no Card, the Cause `deploy-failed`, and the commit, the step, the error and the end of the
  build log, redacted.
  """
  @type deploy_item :: %{
          card: nil,
          cause: String.t(),
          waits_on: String.t(),
          commit: String.t(),
          step: String.t(),
          error: String.t(),
          log_tail: String.t()
        }

  @doc ~S"""
  The items of the failed Deploy `failed` on the list of `role`: one for the TechLead while `failed` names a commit,
  and none for the Owner. Each secret in the error and the log tail is redacted.

      iex> alias Conductor.Core.Facts.DeployFailed
      iex> failed = %DeployFailed{commit: "abc", step: "build", error: "mix compile failed with exit 1", log_tail: "TOKEN=t0k\n"}
      iex> [item] = Conductor.Core.ToDo.deploy(failed, :tech_lead)
      iex> {item.cause, item.commit, item.step, item.log_tail}
      {"deploy-failed", "abc", "build", "TOKEN=[REDACTED]\n"}
      iex> Conductor.Core.ToDo.deploy(failed, :owner)
      []
      iex> Conductor.Core.ToDo.deploy(%DeployFailed{}, :tech_lead)
      []
  """
  @spec deploy(DeployFailed.t() | nil, role()) :: [deploy_item()]
  def deploy(%DeployFailed{commit: commit} = failed, :tech_lead) when is_binary(commit),
    do: [
      %{
        card: nil,
        cause: "deploy-failed",
        waits_on: "a failed Deploy of Conductor",
        commit: commit,
        step: failed.step,
        error: Redact.redact(failed.error || ""),
        log_tail: Redact.redact(failed.log_tail || "")
      }
    ]

  def deploy(_failed, _role), do: []

  @doc "The to-do list of `role` from `open`, the open Stops, at `now`."
  @spec for_role([Stops.open()], role(), DateTime.t()) :: [item()]
  def for_role(open, :owner, now) do
    open
    |> Enum.filter(&delayed?/1)
    |> Enum.sort_by(& &1.began_at, DateTime)
    |> items(now)
  end

  def for_role(open, :tech_lead, now) do
    open
    |> Enum.reject(&delayed?/1)
    |> items(now)
    |> Enum.sort_by(&{&1.time_left == nil, &1.time_left})
  end

  defp delayed?(stop), do: Map.get(stop, :delayed_at) != nil

  defp items(stops, now) do
    for stop <- stops,
        do: %{
          card: stop.card,
          cause: stop.cause,
          waits_on: Stops.words(stop.cause),
          text: Map.get(stop, :text),
          since: stop.began_at,
          delayed_at: Map.get(stop, :delayed_at),
          time_left: Stops.time_left(stop, now)
        }
  end
end
