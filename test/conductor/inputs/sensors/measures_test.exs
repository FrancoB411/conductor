defmodule Conductor.Inputs.Sensors.MeasuresTest do
  # conductor#524: the Measures Sensor reads each prompt of the TechLead chat log from the AI Session Adapter, and
  # keeps only those that `Conductor.Core.EngineerState.from/2` names as the Owner's. conductor#581: it reads the merges
  # of the period from the GitHost and the statuses of master on each merge commit. conductor#611: it reads the page
  # loads of the period that `Conductor.Inputs.PageLoads` keeps. conductor#596: it counts the sentences and the rule
  # breaks of each text of the period. The StateKeeper, the test GitHost
  # and the test Engineer give their answers through Mimic, in this process only.
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog, only: [capture_log: 1]

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.MeasureInputs
  alias Conductor.Inputs.PageLoads
  alias Conductor.Inputs.Sensors.Measures
  alias Conductor.Inputs.Sensors.Measures.FirstClock
  alias Conductor.Runtime.StateKeeper

  @from ~U[2026-12-17 05:00:00Z]
  @to ~U[2026-12-18 05:00:00Z]

  # No session wrote a text, unless the test says so.
  setup do
    Mimic.stub(GitHost, :texts, fn _from, _to -> {:ok, []} end)
    Mimic.stub(Conductor.FakeAISession, :replies, fn _since -> {:ok, []} end)
    :ok
  end

  defp at(seconds), do: @from |> DateTime.add(seconds) |> DateTime.to_unix()

  test "the Measures Sensor keeps the Owner's lines: two typed lines, not the to-do list or the wake-up" do
    wake_up =
      "test/fixtures/hooks/wake_up.json"
      |> File.read!()
      |> Jason.decode!()
      |> get_in(["input", "prompt"])

    to_do =
      Conductor.Prompts.fill("tech_lead/to_do",
        fingerprint: "v1:abc",
        time: "Thu 17 Dec 09:00",
        count: "1 item.",
        items: "1. conductor#446 waits on you."
      )

    prompts = [
      %{at: at(3600), text: "build 446"},
      %{at: at(7200), text: to_do},
      %{at: at(9000), text: wake_up},
      %{at: at(10_800), text: "Ship it."},
      # A line after the end of the day counts in the next day.
      %{at: DateTime.to_unix(@to), text: "Tomorrow."}
    ]

    Mimic.stub(Conductor.FakeAISession, :prompts, fn _since -> {:ok, prompts} end)
    Mimic.stub(Fake, :merged_since, fn _since -> {:ok, []} end)

    Mimic.stub(StateKeeper, :measures_due, fn ->
      {:ok, [%{period: "2026-12-17", from: @from, to: @to}]}
    end)

    test = self()

    Mimic.stub(StateKeeper, :update, fn fact ->
      send(test, {:fact, fact})
      :ok
    end)

    assert Measures.read() == :ok
    assert_received {:fact, %MeasureInputs{period: "2026-12-17", owner_messages: messages}}
    assert messages == [DateTime.add(@from, 3600), DateTime.add(@from, 10_800)]
  end

  test "the Measures Sensor reads each merge of the period, the oldest first, and master's statuses on its merge commit" do
    # Gitea gives each merged pull request updated since the period's start, with the time of its merge as it writes it.
    merges = [
      # A merge whose commit Gitea does not name has no statuses.
      %{card: "conductor#2", merged_at: "2026-12-17T02:00:00-05:00", merge_commit: nil},
      %{card: "conductor#1", merged_at: "2026-12-17T06:00:00.500Z", merge_commit: "abc"},
      # A merge before the period, updated in it, and a merge at the period's end count in no measure of the period.
      %{card: "conductor#3", merged_at: "2026-12-17T04:59:59Z", merge_commit: "def"},
      %{card: "conductor#4", merged_at: "2026-12-18T05:00:00Z", merge_commit: "ghi"}
    ]

    # Today's read starts 7 days back, for the merges of the merge budget (conductor#537).
    since = @to |> DateTime.add(-7 * 86_400) |> DateTime.to_iso8601()
    Mimic.stub(Fake, :merged_since, fn ^since -> {:ok, merges} end)

    Mimic.stub(Fake, :merge_statuses, fn "conductor#1", "abc" ->
      {:ok, %{ci: "failure", failed: ["smoke"], jobs: %{"PR QA / laws (push)" => :passed}}}
    end)

    Mimic.stub(Conductor.FakeAISession, :prompts, fn _since -> {:error, :no_log} end)

    Mimic.stub(StateKeeper, :measures_due, fn ->
      {:ok, [%{period: "2026-12-17", from: @from, to: @to}]}
    end)

    test = self()

    Mimic.stub(StateKeeper, :update, fn fact ->
      send(test, {:fact, fact})
      :ok
    end)

    assert Measures.read() == :ok
    assert_received {:fact, %MeasureInputs{merges: read, owner_messages: :not_measured}}

    assert read == [
             %{
               card: "conductor#1",
               merged_at: DateTime.add(@from, 3600),
               commit: "abc",
               ci: "failure",
               jobs: %{"PR QA / laws (push)" => :passed}
             },
             %{
               card: "conductor#2",
               merged_at: DateTime.add(@from, 7200),
               commit: nil,
               ci: nil,
               jobs: %{}
             }
           ]
  end

  # conductor#537: today's Fact also holds the merges of the merge budget, with the times that Gitea stamped. They are
  # the newest merges of reversible pull requests with green CI, of the last 7 days. A due period's Fact holds none.
  test "today's Fact holds the merges of the merge budget, the newest first, and a due period's Fact none" do
    green = fn seconds -> DateTime.to_unix(DateTime.add(@from, seconds)) end

    merges = [
      %{
        card: "conductor#1",
        merged_at: "2026-12-17T06:00:00Z",
        merge_commit: nil,
        green_at: green.(3000),
        labels: []
      },
      # A merge of the day before still counts in the budget, not in the measures of today.
      %{
        card: "conductor#2",
        merged_at: "2026-12-16T06:00:00Z",
        merge_commit: nil,
        green_at: green.(-86_400),
        labels: []
      },
      %{
        card: "conductor#3",
        merged_at: "2026-12-17T07:00:00Z",
        merge_commit: nil,
        green_at: green.(6000),
        labels: []
      },
      # An irreversible Card, a merge with no green CI, and a Git host that gives neither count in no budget.
      %{
        card: "conductor#4",
        merged_at: "2026-12-17T08:00:00Z",
        merge_commit: nil,
        green_at: green.(9000),
        labels: ["change/irreversible"]
      },
      %{
        card: "conductor#5",
        merged_at: "2026-12-17T09:00:00Z",
        merge_commit: nil,
        green_at: nil,
        labels: []
      },
      %{card: "conductor#6", merged_at: "2026-12-17T10:00:00Z", merge_commit: nil}
    ]

    Mimic.stub(Fake, :merged_since, fn _since -> {:ok, merges} end)
    Mimic.stub(Conductor.FakeAISession, :prompts, fn _since -> {:ok, []} end)

    yesterday = %{period: "2026-12-16", from: DateTime.add(@from, -86_400), to: @from}

    Mimic.stub(StateKeeper, :measures_due, fn ->
      {:ok, [%{period: "2026-12-17", from: @from, to: @to}, yesterday]}
    end)

    test = self()

    Mimic.stub(StateKeeper, :update, fn fact ->
      send(test, {:fact, fact})
      :ok
    end)

    assert Measures.read() == :ok

    assert_received {:fact,
                     %MeasureInputs{period: "2026-12-17", merges: today, budget_merges: budget}}

    assert length(today) == 5

    assert budget == [
             %{
               card: "conductor#3",
               green_at: DateTime.add(@from, 6000),
               merged_at: DateTime.add(@from, 7200)
             },
             %{
               card: "conductor#1",
               green_at: DateTime.add(@from, 3000),
               merged_at: DateTime.add(@from, 3600)
             },
             %{
               card: "conductor#2",
               green_at: DateTime.add(@from, -86_400),
               merged_at: DateTime.add(@from, 3600 - 86_400)
             }
           ]

    assert_received {:fact, %MeasureInputs{period: "2026-12-16", merges: [_], budget_merges: []}}
  end

  test "before the first Clock Fact the StateKeeper gives no period, and the Measures Sensor reads nothing" do
    Mimic.stub(StateKeeper, :measures_due, fn -> {:ok, []} end)
    Mimic.stub(Fake, :merged_since, fn _since -> flunk("read the merges") end)
    Mimic.stub(StateKeeper, :update, fn fact -> flunk("sent #{inspect(fact)}") end)

    assert Measures.read() == {:error, :no_clock}
  end

  test "a failed read of the merges, or of master's statuses on a merge commit, sends no Fact and gives the error" do
    Mimic.stub(Fake, :merged_since, fn _since -> {:error, :down} end)

    Mimic.stub(StateKeeper, :measures_due, fn ->
      {:ok, [%{period: "2026-12-17", from: @from, to: @to}]}
    end)

    Mimic.stub(StateKeeper, :update, fn fact -> flunk("sent #{inspect(fact)}") end)

    assert capture_log(fn -> assert Measures.read() == {:error, :down} end) =~
             "could not read the merges since 2026-12-11 05:00:00Z: :down"

    merge = %{card: "conductor#1", merged_at: "2026-12-17T05:01:00Z", merge_commit: "abc"}
    Mimic.stub(Fake, :merged_since, fn _since -> {:ok, [merge]} end)

    Mimic.stub(Fake, :merge_statuses, fn _card, _commit ->
      {:error, :down}
    end)

    assert capture_log(fn -> assert Measures.read() == {:error, {"conductor#1", :down}} end) =~
             ~s[could not read the merges of 2026-12-17: {"conductor#1", :down}]
  end

  # conductor#722: one read of the merges serves today and each due period, so the first read after a start is short.
  test "one read of the merges serves each period, and a failed period stops no other" do
    test = self()
    yesterday = %{period: "2026-12-16", from: DateTime.add(@from, -86_400), to: @from}
    week = %{period: "2026-W50", from: ~U[2026-12-07 05:00:00Z], to: ~U[2026-12-14 05:00:00Z]}
    merge = &%{card: &1, merged_at: &2, merge_commit: &1, green_at: 1, labels: []}

    merges = [
      merge.("conductor#1", "2026-12-17T06:00:00Z"),
      merge.("conductor#2", "2026-12-16T06:00:00Z"),
      # Before the 7 days of the merge budget.
      merge.("conductor#3", "2026-12-08T06:00:00Z")
    ]

    Mimic.expect(Fake, :merged_since, 1, fn "2026-12-07T05:00:00Z" -> {:ok, merges} end)
    Mimic.stub(Conductor.FakeAISession, :prompts, fn _since -> {:ok, []} end)

    Mimic.stub(Fake, :merge_statuses, fn
      "conductor#2", _commit -> {:error, :down}
      _card, _commit -> {:ok, %{ci: "success"}}
    end)

    Mimic.stub(StateKeeper, :measures_due, fn -> {:ok, [today(), yesterday, week]} end)

    Mimic.stub(StateKeeper, :update, fn fact ->
      send(test, {:fact, fact})
      :ok
    end)

    log =
      capture_log(fn -> assert Measures.read() == {:error, {"conductor#2", :down}} end)

    assert log =~ "could not read the merges of 2026-12-16"

    assert_received {:fact,
                     %MeasureInputs{period: "2026-12-17", merges: [today], budget_merges: budget}}

    assert today.card == "conductor#1"
    assert Enum.map(budget, & &1.card) == ["conductor#1", "conductor#2"]
    assert_received {:fact, %MeasureInputs{period: "2026-W50", merges: [%{card: "conductor#3"}]}}
    refute_received {:fact, _fact}
  end

  test "the Measures Sensor reads the page loads of the period; a store that does not answer gives not measured" do
    loads = [{DateTime.add(@from, 9 * 3600), 1.2}, {DateTime.add(@from, 9 * 3600), 0.4}]
    Mimic.stub(PageLoads, :between, fn @from, @to -> {:ok, loads} end)
    Mimic.stub(Fake, :merged_since, fn _since -> {:ok, []} end)
    Mimic.stub(Conductor.FakeAISession, :prompts, fn _since -> {:ok, []} end)

    Mimic.stub(StateKeeper, :measures_due, fn ->
      {:ok, [%{period: "2026-12-17", from: @from, to: @to}]}
    end)

    test = self()

    Mimic.stub(StateKeeper, :update, fn fact ->
      send(test, {:fact, fact})
      :ok
    end)

    assert Measures.read() == :ok
    assert_received {:fact, %MeasureInputs{page_loads: ^loads}}

    Mimic.stub(PageLoads, :between, fn _from, _to -> {:error, {:exit, :noproc}} end)

    assert capture_log(fn -> assert Measures.read() == :ok end) =~
             "could not read the page loads"

    assert_received {:fact, %MeasureInputs{page_loads: :not_measured}}
  end

  # conductor#596: the Fact has the time and the two counts of each text, never the text.
  describe "the texts of the sessions" do
    setup do
      Mimic.stub(Fake, :merged_since, fn _since -> {:ok, []} end)
      Mimic.stub(PageLoads, :between, fn _from, _to -> {:ok, []} end)
      Mimic.stub(Conductor.FakeAISession, :prompts, fn _since -> {:ok, []} end)
      Mimic.stub(StateKeeper, :measures_due, fn -> {:ok, [today()]} end)
      test = self()

      Mimic.stub(StateKeeper, :update, fn fact ->
        send(test, {:fact, fact})
        :ok
      end)

      :ok
    end

    test "Many: the Sensor counts each text of the Git host and each reply of the TechLead in the period" do
      Mimic.stub(GitHost, :texts, fn @from, @to ->
        {:ok, [%{at: at(180), text: "Last."}, %{at: at(60), text: "Hi. Card 5 is next."}]}
      end)

      since = DateTime.to_unix(@from)

      Mimic.stub(Conductor.FakeAISession, :replies, fn ^since ->
        # The Sensor counts a reply after the end of the day in the next day.
        {:ok, [%{at: at(120), text: "Done."}, %{at: DateTime.to_unix(@to), text: "Tomorrow."}]}
      end)

      assert Measures.read() == :ok
      assert_received {:fact, %MeasureInputs{texts: texts}}

      # Oldest first, whatever the order of the Git host.
      assert texts == [
               {DateTime.add(@from, 60), 2, 1},
               {DateTime.add(@from, 120), 1, 0},
               {DateTime.add(@from, 180), 1, 0}
             ]
    end

    test "Exceptions: the Sensor sends the texts as not measured when it cannot read the chat log" do
      Mimic.stub(GitHost, :texts, fn _from, _to -> {:ok, [%{at: at(60), text: "Done."}]} end)
      Mimic.stub(Conductor.FakeAISession, :replies, fn _since -> {:error, :no_log} end)

      assert capture_log(fn -> assert Measures.read() == :ok end) =~
               "could not read the TechLead replies: :no_log"

      assert_received {:fact, %MeasureInputs{texts: :not_measured, merges: []}}
    end

    test "Exceptions: the Sensor sends no Fact and gives the error when it cannot read the Git host" do
      Mimic.stub(GitHost, :texts, fn _from, _to -> {:error, :down} end)

      assert capture_log(fn -> assert Measures.read() == {:error, :down} end) =~
               "could not read the texts of 2026-12-17: :down"

      refute_received {:fact, _fact}
    end
  end

  # conductor#685: the loop of the Sensor reads through `Measures.FirstClock`: it waits for the StateKeeper's first
  # Clock Fact, then reads. So the read at a start is not lost before that Fact.
  describe "the wait for the first Clock Fact" do
    setup do
      Mimic.stub(Conductor.FakeAISession, :prompts, fn _since -> {:ok, []} end)
      Mimic.stub(PageLoads, :between, fn _from, _to -> {:ok, []} end)
      Mimic.stub(Fake, :merged_since, fn _since -> {:ok, []} end)
      test = self()

      Mimic.stub(StateKeeper, :update, fn fact ->
        send(test, {:fact, fact})
        :ok
      end)

      :ok
    end

    test "Zero: with the Clock Fact there, the Sensor reads at once, with one ask" do
      asks = answers([{:ok, [today()]}])

      assert FirstClock.read(30_000) == :ok
      assert_received {:fact, %MeasureInputs{period: "2026-12-17"}}
      # One ask to wait, one to read.
      assert :counters.get(asks, 1) == 2
    end

    test "One: the Clock Fact comes after two asks, and the Sensor reads right after it" do
      asks = answers([{:ok, []}, {:error, :read_failed}, {:ok, [today()]}])

      log = capture_log(fn -> assert FirstClock.read(30_000) == :ok end)

      refute log =~ "waited"
      assert_received {:fact, %MeasureInputs{period: "2026-12-17"}}
      assert :counters.get(asks, 1) == 4
    end

    test "Boundaries: at the limit with no Clock Fact, the Sensor logs the wait, reads, and sends nothing" do
      _asks = answers([{:ok, []}])

      log = capture_log(fn -> assert FirstClock.read(0) == {:error, :no_clock} end)

      assert log =~ "waited 0 ms for the first Clock Fact"
      refute_received {:fact, _fact}
    end

    test "Exceptions: a StateKeeper that does not answer is no Clock Fact: the Sensor waits, then logs and sends nothing" do
      _asks = answers([{:error, {:exit, :noproc}}])

      log = capture_log(fn -> assert FirstClock.read(150) == {:error, {:exit, :noproc}} end)

      assert log =~
               "waited 150 ms for the first Clock Fact, and reads with none: {:error, {:exit, :noproc}}"

      assert log =~ "could not read the due periods: {:exit, :noproc}"
      refute_received {:fact, _fact}
    end
  end

  defp today, do: %{period: "2026-12-17", from: @from, to: @to}

  # The StateKeeper gives each answer of `answers` in turn, then the last one again. The counter counts the asks.
  defp answers(answers) do
    asks = :counters.new(1, [])

    Mimic.stub(StateKeeper, :measures_due, fn ->
      :counters.add(asks, 1, 1)
      Enum.at(answers, min(:counters.get(asks, 1), length(answers)) - 1)
    end)

    asks
  end
end
