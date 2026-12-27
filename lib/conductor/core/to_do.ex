defmodule Conductor.Core.ToDo do
  @moduledoc """
  One to-do list mechanism, filtered by Role (conductor#83). The function is pure: the StateKeeper reads the open Stops
  and the time of the last Clock Fact, and the to-do Query of the API serves the list.

  Each item names the one Actor who ends its Stop (`ender`, `Conductor.Core.Stops.ender/1`, conductor#650), and the
  lists follow it alone:

  - **The Owner's list holds only the Owner's Delays:** the open Stops that the Owner ends and that passed their time
    budget (`delayed_at`). The comment of each Delay names who must act (`Conductor.Core.Stops.alert/1`). The oldest
    comes first. The StateKeeper adds each Wait that the TechLead did not see in time (`not_acknowledged/2`,
    `Conductor.Core.ToDoReads`).
  - **The TechLead's list holds every other open Stop:** each Stop under its budget, so the TechLead can end it before
    it becomes a Delay, and each Delay that the Owner does not end, such as a wait on CI past its budget. The one with
    the least time left comes first; a Stop with no budget (`session-not-ended`) comes last. Each item holds the text
    of its Stop, such as the rules that the text of a `spec-invalid` Card breaks (conductor#199), or an Engineer's
    question (conductor#650).

  - **The TechLead's list also holds the last failed Deploy of Conductor** (conductor#213), first, while the
    failed-commit file names it (`Conductor.Core.Facts.DeployFailed`): one item with the commit, the failed step, the
    error and the end of the build log, each secret redacted (`Conductor.Core.Helpers.Redact`). The file names one
    commit, so the list holds one such item at most, however often Deploy reads master at that commit.

  - **The TechLead's list also holds each red master** (conductor#777): one item for each repo whose newest finished CI of
    master failed (`red_master/2`). It names the failed CI jobs and each Card that merged since the last green master.
    The item goes when a newer commit of master is green.

  - **The TechLead's list also holds each comment that holds a marker of Conductor with no valid signature**
    (conductor#760): one item for each comment on an open Card. The item goes when the comment goes or the Card is Done.

  - **The Owner's list also holds each unreachable Sensor** (conductor#205), first: a pull Sensor with two failed
    reads in a row. `put_read/2` counts them from each `SensorRead` Fact, and the StateKeeper keeps the counts, in
    memory only. One item for each Sensor, with its last result and its failures in a row, so the list holds at most
    one such item for each Sensor. One read that ends takes the item off.

  - **The TechLead's list also holds each capacity signal near its budget, past it, or with no data** (conductor#669;
    `Conductor.Core.Capacity`), once at most: only the TechLead ends it (conductor#782). A signal past its budget has a
    key of its own, so the TechLead hears of it also after a read of its warning.

  - **The TechLead's list goes into the TechLead's session** (conductor#275): `key/1` names each item, `fingerprint/1`
    names the list, and `text/1` writes its items, one numbered block for each item, with `NEW` before each item that
    the TechLead did not read (conductor#329).

  A Card has at most one open Stop (a unique index of the `stops` table), so each list holds a Card once at most, and
  the Owner's list holds at most one Delay for each Card.
  """

  alias Conductor.Core.Capacity.Crossings
  alias Conductor.Core.Facts.DeployFailed
  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Helpers.Redact
  alias Conductor.Core.Stops

  @typedoc "The Role whose list to give."
  @type role :: :owner | :tech_lead

  @typedoc """
  One item of a list: the Card, the id of its open Stop (nil for none), the Cause of its Stop and its words, the one
  Actor who ends it (conductor#650), the text of the Stop (such as the refusal of the
  AI Coding Tool's guard and the Card's line, conductor#222; nil for none), the start of the Stop, the time it became
  a Delay (nil for a Wait), and the seconds left of its time budget (nil for no budget, below 0 for a Delay).
  """
  @type item :: %{
          card: String.t(),
          stop: pos_integer() | nil,
          cause: String.t(),
          waits_on: String.t(),
          ender: String.t(),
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
  The item of a red master (conductor#777): no Card, the Cause `master-red`, its line, the repo, the red commit, its failed
  CI jobs and the Cards that merged since the last green master.
  """
  @type master_item :: %{
          card: nil,
          cause: String.t(),
          waits_on: String.t(),
          repo: String.t(),
          commit: String.t(),
          failed: [String.t()],
          merged: [String.t()]
        }

  @typedoc """
  The item of a comment that holds a marker with no valid signature: no Card, the Cause `unsigned-comment`, and the
  comment as `<repo>#<n>/<id>`.
  """
  @type unsigned_item :: %{
          card: nil,
          cause: String.t(),
          waits_on: String.t(),
          comment: String.t()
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

  @typedoc """
  The item of a capacity signal near or past its budget (conductor#669): no Card, the Cause `capacity`, its line, such as
  `server memory at 70% of 85% (82% of budget)`, the name of the signal and its state.
  """
  @type capacity_item :: %{
          card: nil,
          cause: String.t(),
          waits_on: String.t(),
          signal: String.t(),
          state: :warn | :over | :no_data
        }

  @typedoc "The last result and the failed reads in a row of each pull Sensor, by name: one entry for each Sensor."
  @type sensor_reads :: %{atom() => %{failures: non_neg_integer(), result: atom()}}

  # The name of each pull Sensor on the Owner's list.
  @sensor_names %{
    board: "Board",
    capacity: "Capacity",
    ci: "CI",
    ci_log: "CILog",
    engineers: "Engineers",
    git_host: "GitHost",
    master_ci: "MasterCI",
    measures: "Measures"
  }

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

  @doc """
  The items of `masters`, the newest commits of master of each repo (`Conductor.Core.Facts.MasterCI`, conductor#777), on
  the list of `role`: one for the TechLead for each repo whose newest finished CI of master failed, and none for the
  Owner. While CI runs on a newer commit, the item stays.

      iex> commits = [
      ...>   %{sha: "c3", ci: "pending", failed: [], card: "conductor#3"},
      ...>   %{sha: "b2", ci: "failure", failed: ["PR QA / suite (push)"], card: "conductor#2"},
      ...>   %{sha: "a1", ci: "success", failed: [], card: "conductor#1"}
      ...> ]
      iex> [item] = Conductor.Core.ToDo.red_master(%{"conductor" => commits}, :tech_lead)
      iex> item.waits_on
      "CI failed on master of conductor at commit b2: PR QA / suite (push). " <>
        "Merged since the last green master: conductor#3, conductor#2"
      iex> Conductor.Core.ToDo.red_master(%{"conductor" => tl(tl(commits))}, :tech_lead)
      []
      iex> Conductor.Core.ToDo.red_master(%{"conductor" => commits}, :owner)
      []
  """
  @spec red_master(%{String.t() => [map()]}, role()) :: [master_item()]
  def red_master(masters, :tech_lead) do
    for {repo, commits} <- Enum.sort(masters),
        %{ci: "failure"} = red <- [Enum.find(commits, &(&1.ci in ["success", "failure"]))],
        merged =
          commits |> Enum.take_while(&(&1.ci != "success")) |> Enum.map(&(&1.card || &1.sha)),
        do: %{
          card: nil,
          cause: "master-red",
          waits_on:
            "CI failed on master of #{repo} at commit #{red.sha}: #{Enum.join(red.failed, ", ")}. " <>
              "Merged since the last green master: #{Enum.join(merged, ", ")}",
          repo: repo,
          commit: red.sha,
          failed: red.failed,
          merged: merged
        }
  end

  def red_master(_masters, _role), do: []

  @doc ~S"""
  The items of `unsigned`, the ids of the comments of each Card that hold a marker with no valid signature
  (conductor#760), on the list of `role`: one for each comment for the TechLead, and none for the Owner.

      iex> [item] = Conductor.Core.ToDo.unsigned(%{"c#1" => [7], "c#2" => []}, :tech_lead)
      iex> {item.cause, item.comment}
      {"unsigned-comment", "c#1/7"}
      iex> item.waits_on
      "the comment 7 on c#1 holds a marker that Conductor did not sign, so it counts for nothing"
      iex> Conductor.Core.ToDo.unsigned(%{"c#1" => [7]}, :owner)
      []
  """
  @spec unsigned(%{String.t() => [pos_integer()]}, role()) :: [unsigned_item()]
  def unsigned(unsigned, :tech_lead) do
    for {card, ids} <- Enum.sort(unsigned),
        id <- ids,
        do: %{
          card: nil,
          cause: "unsigned-comment",
          waits_on:
            "the comment #{id} on #{card} holds a marker that Conductor did not sign, so it counts for nothing",
          comment: "#{card}/#{id}"
        }
  end

  def unsigned(_unsigned, _role), do: []

  @doc "True when `key` is the key of an item of `unsigned/2`."
  @spec unsigned_key?(String.t()) :: boolean()
  def unsigned_key?(key), do: String.starts_with?(key, "unsigned-comment ")

  @doc """
  The items of the capacity signals of `kept` (`Conductor.Core.Capacity.Crossings.put/2`) on the list of `role`, in order of name:
  each signal near its budget, past it or with no data for the TechLead, and none for the Owner.

      iex> kept = %{"server swap" => %{state: :over, words: "server swap at 80% of 50% (160% of budget)"}}
      iex> [item] = Conductor.Core.ToDo.capacity(kept, :tech_lead)
      iex> {item.cause, item.signal, item.waits_on}
      {"capacity", "server swap", "server swap at 80% of 50% (160% of budget)"}
      iex> Conductor.Core.ToDo.capacity(kept, :owner)
      []
  """
  @spec capacity(Crossings.kept(), role()) :: [capacity_item()]
  def capacity(kept, :tech_lead) do
    for {signal, %{state: state, words: words}} <- Enum.sort(kept),
        state != :ok,
        do: %{card: nil, cause: "capacity", waits_on: words, signal: signal, state: state}
  end

  def capacity(_kept, _role), do: []

  @doc "The to-do list of `role` from `open`, the open Stops, at `now`."
  @spec for_role([Stops.open()], role(), DateTime.t()) :: [item()]
  def for_role(open, :owner, now) do
    open
    |> Enum.filter(&owners?/1)
    |> Enum.sort_by(& &1.began_at, DateTime)
    |> items(now)
  end

  def for_role(open, :tech_lead, now) do
    open
    |> Enum.reject(&owners?/1)
    |> items(now)
    |> Enum.sort_by(&{&1.time_left == nil, &1.time_left})
  end

  # A Delay of a Stop that the Owner ends (conductor#650): only such a Stop leaves the TechLead's list for the Owner's.
  defp owners?(stop), do: Map.get(stop, :delayed_at) != nil and Stops.ender(stop) == "owner"

  defp items(stops, now) do
    for stop <- stops,
        do: %{
          card: stop.card,
          stop: Map.get(stop, :id),
          cause: stop.cause,
          waits_on: Stops.words(stop.cause),
          ender: Stops.ender(stop),
          text: Map.get(stop, :text),
          since: stop.began_at,
          delayed_at: Map.get(stop, :delayed_at),
          time_left: Stops.time_left(stop, now)
        }
  end

  @doc """
  The key of `item`, an item of the TechLead's list: its Card, its Cause and its start. The key of a failed Deploy holds
  its commit, the key of a capacity signal its name and whether it is past its budget, and the key of a comment with no valid signature the comment. A
  Stop that ends and starts again gives a new key, so the TechLead hears of it again (conductor#275).

      iex> Conductor.Core.ToDo.key(%{card: "conductor#1", cause: "ci-failed", since: ~U[2026-12-05 20:00:00Z]})
      "conductor#1 ci-failed 2026-12-05T20:00:00Z"
      iex> Conductor.Core.ToDo.key(%{card: nil, cause: "deploy-failed", commit: "abc"})
      "deploy-failed abc"
      iex> Conductor.Core.ToDo.key(%{card: nil, cause: "capacity", signal: "server memory"})
      "capacity server memory"
      iex> Conductor.Core.ToDo.key(%{card: nil, cause: "capacity", signal: "server memory", state: :over})
      "capacity server memory over"
  """
  @spec key(item() | deploy_item() | master_item() | unsigned_item() | capacity_item()) ::
          String.t()
  def key(%{card: nil, cause: cause, commit: commit}), do: cause <> " " <> commit

  def key(%{card: nil, cause: cause, signal: signal, state: :over}),
    do: cause <> " " <> signal <> " over"

  def key(%{card: nil, cause: cause, signal: signal}), do: cause <> " " <> signal

  def key(%{card: nil, cause: cause, comment: comment}), do: cause <> " " <> comment

  def key(%{card: card, cause: cause, since: since}),
    do: Enum.join([card, cause, DateTime.to_iso8601(since)], " ")

  @doc """
  The fingerprint, `v1:<hex>`, of the TechLead's list `items` (conductor#275): the hash of the key of each item, in
  order (`Conductor.Core.Fingerprinter.hash/1`). The same items give the same fingerprint, also after a restart, and an
  item that comes, goes or starts again gives a new one. The time left of an item does not change it.
  """
  @spec fingerprint([item() | deploy_item() | master_item() | unsigned_item() | capacity_item()]) ::
          String.t()
  def fingerprint(items), do: Fingerprinter.hash(Enum.map(items, &key/1))

  @doc ~S"""
  The fingerprint of a list that `prompt` names, as `priv/prompts/tech_lead/to_do.md` writes it: the line `TODO LIST`,
  then the line `v1:<hex>` (conductor#329). Nil when it names none.

      iex> Conductor.Core.ToDo.fingerprint_in("TODO LIST\nv1:" <> String.duplicate("a", 64) <> "\n2026-12-07 6:26 PM EST")
      "v1:" <> String.duplicate("a", 64)
      iex> Conductor.Core.ToDo.fingerprint_in("Go on.")
      nil
      iex> Conductor.Core.ToDo.fingerprint_in(nil)
      nil
  """
  @spec fingerprint_in(String.t() | nil) :: String.t() | nil
  def fingerprint_in(prompt) when is_binary(prompt) do
    case Regex.run(~r/TODO LIST\r?\n(v1:[0-9a-f]{64})/, prompt) do
      [_whole, fingerprint] -> fingerprint
      nil -> nil
    end
  end

  def fingerprint_in(_prompt), do: nil

  @doc ~S"""
  The items of the TechLead's list, for the prompt `priv/prompts/tech_lead/to_do.md` (conductor#275, conductor#329): one
  block for each item, numbered from 1, with a blank line between blocks. The first line of a block holds `NEW` when
  the item's `:new` is true, an item that no list that the TechLead read held (`Conductor.Core.ToDoReads` marks each
  item), then the Card, the words and the Cause, and the time left. The next lines hold the text of the Stop, cut to
  300 characters, with no blank line in it, so a blank line always ends a block.

      iex> item = %{card: "conductor#1", cause: "ci-failed", waits_on: "CI failed", text: "Red\n\nlog",
      ...>   since: ~U[2026-12-05 20:00:00Z], time_left: 600, new: true}
      iex> Conductor.Core.ToDo.text([item])
      "1. NEW conductor#1 CI failed (ci-failed), 10 min left:\nRed\nlog"
      iex> Conductor.Core.ToDo.text([%{item | new: false}, %{item | card: "conductor#2", text: nil, new: false}])
      "1. conductor#1 CI failed (ci-failed), 10 min left:\nRed\nlog\n\n2. conductor#2 CI failed (ci-failed), 10 min left."
  """
  @spec text([item() | deploy_item() | master_item() | unsigned_item() | capacity_item()]) ::
          String.t()
  def text(items) do
    items
    |> Enum.with_index(1)
    |> Enum.map_join("\n\n", fn {item, number} -> "#{number}. " <> new(item) <> block(item) end)
  end

  @doc ~S"""
  The text of `text/1`, with the link of each Card's page after the Card (conductor#505). The function `link` gives
  the link of a Card. The TechLead then gives the Owner a link that opens on any device. Only the first line of each
  block names its Card. No Stop text holds a blank line, so no line of a Stop text gets a link.

      iex> link = &("https://git.example.org/issues/" <> String.replace(&1, "conductor#", ""))
      iex> Conductor.Core.ToDo.with_links("1. NEW conductor#1 CI failed (ci-failed), 10 min left:\nconductor#9 x", link)
      "1. NEW conductor#1 (https://git.example.org/issues/1) CI failed (ci-failed), 10 min left:\nconductor#9 x"
      iex> Conductor.Core.ToDo.with_links("1. a failed Deploy of Conductor at commit abc, step build.", link)
      "1. a failed Deploy of Conductor at commit abc, step build."
  """
  @spec with_links(String.t(), (String.t() -> String.t())) :: String.t()
  def with_links(text, link) do
    text
    |> String.split("\n\n")
    |> Enum.map_join("\n\n", &link_block(&1, link))
  end

  defp link_block(block, link) do
    case Regex.run(~r/\A(\d+\. (?:NEW )?)([\w.-]+#\d+) /, block) do
      [head, start, card] ->
        start <> card <> " (#{link.(card)}) " <> String.replace_prefix(block, head, "")

      nil ->
        block
    end
  end

  defp new(%{new: true}), do: "NEW "
  defp new(_item), do: ""

  defp block(%{card: nil, commit: _commit, merged: _cards, waits_on: words}), do: words <> "."

  defp block(%{card: nil, commit: commit, step: step, error: error}),
    do: with_text("a failed Deploy of Conductor at commit #{commit}, step #{step}", error)

  defp block(%{card: nil, comment: _comment, waits_on: words}), do: with_text(words, nil)

  defp block(%{card: nil, signal: _signal, waits_on: words}), do: words <> "."

  defp block(%{card: card, cause: cause, waits_on: words} = item),
    do: with_text("#{card} #{words} (#{cause}), #{left(item[:time_left])}", item[:text])

  defp left(nil), do: "no time budget"
  defp left(seconds), do: "#{max(div(seconds, 60), 0)} min left"

  # The heading, then the text on the next lines, or the heading alone when the text is empty.
  defp with_text(heading, text) do
    case lines(text) do
      "" -> heading <> "."
      lines -> heading <> ":\n" <> lines
    end
  end

  # The text cut to 300 characters, with each line trimmed and each empty line dropped.
  defp lines(text) when is_binary(text) do
    text
    |> String.slice(0, 300)
    |> String.split(~r/\R/)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n")
  end

  defp lines(_text), do: ""

  @doc """
  The item of the Owner's list for `item`, an item of the TechLead's list since `joined_at` that no read list held
  within `ack_within` seconds (conductor#275): the Cause `not-acknowledged`, its words, the start of
  the TechLead's wait for it, and the words of the Cause of the item as its text. It keeps the comment of an item of
  `unsigned/2` and the signal of an item of `capacity/2`, which tell the items of no Card apart.
  """
  @spec not_acknowledged(
          item() | deploy_item() | master_item() | unsigned_item() | capacity_item(),
          DateTime.t()
        ) ::
          map()
  def not_acknowledged(item, joined_at),
    do:
      %{
        card: item.card,
        stop: item[:stop],
        cause: "not-acknowledged",
        waits_on: Stops.words("not-acknowledged"),
        ender: Stops.ender(%{cause: "not-acknowledged"}),
        text: "The TechLead did not see this: " <> item.waits_on,
        since: joined_at,
        delayed_at: nil,
        time_left: nil
      }
      |> Map.merge(Map.take(item, [:comment, :signal]))
end
