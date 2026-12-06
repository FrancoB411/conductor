defmodule Conductor.Core.ToDo do
  @moduledoc """
  One to-do list mechanism, filtered by Role (conductor#83). The function is pure: the StateKeeper reads the open Stops
  and the time of the last Clock Fact, and the to-do Query of the API serves the list.

  - **The Owner's list holds only Delays:** the open Stops that passed their time budget (`delayed_at`). The comment
    of each Delay names who must act (`Conductor.Core.Stops.alert/1`). The oldest comes first. The StateKeeper adds
    each Wait that the TechLead did not see in time (`not_acknowledged/2`, `Conductor.Core.ToDoReads`).
  - **The TechLead's list holds the Waits under their budget:** the open Stops that are not Delays yet, so the TechLead
    can end them before they become Delays. The one with the least time left comes first; a Stop with no budget
    (`session-not-ended`) comes last. Each item holds the text of its Stop, such as the rules that the
    text of a `spec-invalid` Card breaks (conductor#199).

  - **The TechLead's list also holds the last failed Deploy of Conductor** (conductor#213), first, while the
    failed-commit file names it (`Conductor.Core.Facts.DeployFailed`): one item with the commit, the failed step, the
    error and the end of the build log, each secret redacted (`Conductor.Core.Helpers.Redact`). The file names one
    commit, so the list holds one such item at most, however often Deploy reads master at that commit.

  - **The Owner's list also holds each unreachable Sensor** (conductor#205), first: a pull Sensor with two failed
    reads in a row. `put_read/2` counts them from each `SensorRead` Fact, and the StateKeeper keeps the counts, in
    memory only. One item for each Sensor, with its last result and its failures in a row, so the list holds at most
    one such item for each Sensor. One read that ends takes the item off.

  - **The TechLead's list goes into the TechLead's session** (conductor#275): `key/1` names each item, `fingerprint/1`
    names the list, and `text/2` writes it as one line, with `NEW` before each item that the TechLead did not read.

  A Card has at most one open Stop (a unique index of the `stops` table), so each list holds a Card once at most, and
  the Owner's list holds at most one Delay for each Card.
  """

  alias Conductor.Core.Facts.DeployFailed
  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Helpers.Redact
  alias Conductor.Core.Stops

  @typedoc "The Role whose list to give."
  @type role :: :owner | :tech_lead

  @typedoc """
  One item of a list: the Card, the id of its open Stop (nil for none), the Cause of its Stop and its words, the text of the Stop (such as the refusal of the
  AI Coding Tool's guard and the Card's line, conductor#222; nil for none), the start of the Stop, the time it became
  a Delay (nil for a Wait), and the seconds left of its time budget (nil for no budget, below 0 for a Delay).
  """
  @type item :: %{
          card: String.t(),
          stop: pos_integer() | nil,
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
          stop: Map.get(stop, :id),
          cause: stop.cause,
          waits_on: Stops.words(stop.cause),
          text: Map.get(stop, :text),
          since: stop.began_at,
          delayed_at: Map.get(stop, :delayed_at),
          time_left: Stops.time_left(stop, now)
        }
  end

  @doc """
  The key of `item`, an item of the TechLead's list: its Card, its Cause and its start, or for a failed Deploy its
  commit. A Stop that ends and starts again gives a new key, so the TechLead hears of it again (conductor#275).

      iex> Conductor.Core.ToDo.key(%{card: "conductor#1", cause: "ci-failed", since: ~U[2026-12-05 20:00:00Z]})
      "conductor#1 ci-failed 2026-12-05T20:00:00Z"
      iex> Conductor.Core.ToDo.key(%{card: nil, cause: "deploy-failed", commit: "abc"})
      "deploy-failed abc"
  """
  @spec key(item() | deploy_item()) :: String.t()
  def key(%{card: nil, cause: cause, commit: commit}), do: cause <> " " <> commit

  def key(%{card: card, cause: cause, since: since}),
    do: Enum.join([card, cause, DateTime.to_iso8601(since)], " ")

  @doc """
  The fingerprint, `v1:<hex>`, of the TechLead's list `items` (conductor#275): the hash of the key of each item, in
  order (`Conductor.Core.Fingerprinter.hash/1`). The same items give the same fingerprint, also after a restart, and an
  item that comes, goes or starts again gives a new one. The time left of an item does not change it.
  """
  @spec fingerprint([item() | deploy_item()]) :: String.t()
  def fingerprint(items), do: Fingerprinter.hash(Enum.map(items, &key/1))

  @doc """
  The fingerprint of a list that `prompt` names, as `text/1` and `priv/prompts/tech_lead/to_do.md` write it (`list
  v1:<hex>`), or nil when it names none.

      iex> Conductor.Core.ToDo.fingerprint_in("This is your to-do list v1:" <> String.duplicate("a", 64) <> ", 1 item")
      "v1:" <> String.duplicate("a", 64)
      iex> Conductor.Core.ToDo.fingerprint_in("Go on.")
      nil
      iex> Conductor.Core.ToDo.fingerprint_in(nil)
      nil
  """
  @spec fingerprint_in(String.t() | nil) :: String.t() | nil
  def fingerprint_in(prompt) when is_binary(prompt) do
    case Regex.run(~r/to-do list (v1:[0-9a-f]{64})/, prompt) do
      [_whole, fingerprint] -> fingerprint
      nil -> nil
    end
  end

  def fingerprint_in(_prompt), do: nil

  @doc ~S"""
  The items of the TechLead's list as one line, for the prompt `priv/prompts/tech_lead/to_do.md` (conductor#275): one
  part for each item, split by ` | `, with `NEW` before an item whose key is not in `seen`, the keys of the lists that
  the TechLead read. Each part names the Card, the words and the Cause, the time left, and the text of the Stop, cut
  to 300 characters. The AI Session Adapter types one line, so each line break becomes a space.

      iex> item = %{card: "conductor#1", cause: "ci-failed", waits_on: "CI failed", text: "Red\nlog",
      ...>   since: ~U[2026-12-05 20:00:00Z], time_left: 600}
      iex> Conductor.Core.ToDo.text([item], MapSet.new())
      "NEW conductor#1 CI failed (ci-failed), 10 min left: Red log"
      iex> Conductor.Core.ToDo.text([item], MapSet.new([Conductor.Core.ToDo.key(item)]))
      "conductor#1 CI failed (ci-failed), 10 min left: Red log"
  """
  @spec text([item() | deploy_item()], MapSet.t(String.t())) :: String.t()
  def text(items, seen),
    do: Enum.map_join(items, " | ", &(new(&1, seen) <> part(&1)))

  defp new(item, seen), do: if(MapSet.member?(seen, key(item)), do: "", else: "NEW ")

  defp part(%{card: nil, commit: commit, step: step, error: error}),
    do: one_line("a failed Deploy of Conductor at commit #{commit}, step #{step}: #{error}")

  defp part(%{card: card, cause: cause, waits_on: words} = item),
    do:
      one_line("#{card} #{words} (#{cause}), #{left(item[:time_left])}" <> stop_text(item[:text]))

  defp left(nil), do: "no time budget"
  defp left(seconds), do: "#{max(div(seconds, 60), 0)} min left"

  defp stop_text(text) when is_binary(text) and text != "", do: ": " <> String.slice(text, 0, 300)
  defp stop_text(_text), do: ""

  defp one_line(text), do: text |> String.replace(~r/\s+/, " ") |> String.trim()

  @doc """
  The item of the Owner's list for `item`, an item of the TechLead's list that Conductor typed at `typed_at` and that no
  read list held within `ack_within` seconds (conductor#275): the Cause `not-acknowledged`, its words, the start of
  the TechLead's wait for it, and the words of the Cause of the item as its text.
  """
  @spec not_acknowledged(item() | deploy_item(), DateTime.t()) :: map()
  def not_acknowledged(item, typed_at),
    do: %{
      card: item.card,
      stop: item[:stop],
      cause: "not-acknowledged",
      waits_on: Stops.words("not-acknowledged"),
      text: "The TechLead did not see this: " <> item.waits_on,
      since: typed_at,
      delayed_at: nil,
      time_left: nil
    }
end
