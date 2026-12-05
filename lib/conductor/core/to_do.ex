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

  - **The Owner's list also holds each unreachable Sensor** (conductor#205), first: a pull Sensor with two failed
    reads in a row. `put_read/2` counts them from each `SensorRead` Fact, and the StateKeeper keeps the counts, in
    memory only. One item for each Sensor, with its last result and its failures in a row, so the list holds at most
    one such item for each Sensor. One read that ends takes the item off.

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

  @typedoc """
  The item of an unreachable Sensor: no Card, the Cause `sensor-unreachable`, the Sensor, its last result (`timeout` or
  `error`) and its failed reads in a row.
  """
  @type sensor_item :: %{
          card: nil,
          cause: String.t(),
          waits_on: String.t(),
          sensor: atom(),
          result: atom(),
          failures: pos_integer()
        }

  @typedoc "The last result and the failed reads in a row of each pull Sensor, by name: one entry for each Sensor."
  @type sensor_reads :: %{atom() => %{failures: non_neg_integer(), result: atom()}}

  # The name of each pull Sensor on the Owner's list.
  @sensor_names %{board: "Board", engineers: "Engineers", git_host: "GitHost"}

  # The failed reads in a row that make a Sensor unreachable.
  @unreachable_at 2

  @doc """
  `reads` with the end of one read, a `SensorRead` Fact, put in: a read that ended sets the Sensor's failures to 0,
  and a timeout or an error adds one.

      iex> alias Conductor.Core.Facts.SensorRead
      iex> reads = Conductor.Core.ToDo.put_read(%{}, %SensorRead{sensor: :board, result: :timeout})
      iex> reads = Conductor.Core.ToDo.put_read(reads, %SensorRead{sensor: :board, result: :error})
      iex> reads.board
      %{failures: 2, result: :error}
      iex> Conductor.Core.ToDo.put_read(reads, %SensorRead{sensor: :board, result: :ok}).board
      %{failures: 0, result: :ok}
  """
  @spec put_read(sensor_reads(), %{sensor: atom(), result: atom()}) :: sensor_reads()
  def put_read(reads, %{sensor: sensor, result: :ok}),
    do: Map.put(reads, sensor, %{failures: 0, result: :ok})

  def put_read(reads, %{sensor: sensor, result: result}) do
    failures = get_in(reads, [sensor, :failures]) || 0
    Map.put(reads, sensor, %{failures: failures + 1, result: result})
  end

  @doc """
  The items of the unreachable Sensors of `reads` (`put_read/2`) on the list of `role`, in order of name: one for each
  for the Owner, and none for the TechLead.

      iex> alias Conductor.Core.Facts.SensorRead
      iex> reads = Conductor.Core.ToDo.put_read(%{}, %SensorRead{sensor: :board, result: :timeout})
      iex> Conductor.Core.ToDo.sensors(reads, :owner)
      []
      iex> reads = Conductor.Core.ToDo.put_read(reads, %SensorRead{sensor: :board, result: :timeout})
      iex> [item] = Conductor.Core.ToDo.sensors(reads, :owner)
      iex> {item.cause, item.waits_on, item.result, item.failures}
      {"sensor-unreachable", "the Board Sensor cannot read", :timeout, 2}
      iex> Conductor.Core.ToDo.sensors(reads, :tech_lead)
      []
  """
  @spec sensors(sensor_reads(), role()) :: [sensor_item()]
  def sensors(reads, :owner) do
    for {sensor, %{failures: failures}} <- Enum.sort(reads),
        failures >= @unreachable_at,
        do: %{
          card: nil,
          cause: "sensor-unreachable",
          waits_on: "the #{Map.get(@sensor_names, sensor, sensor)} Sensor cannot read",
          sensor: sensor,
          result: reads[sensor].result,
          failures: reads[sensor].failures
        }
  end

  def sensors(_reads, _role), do: []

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
