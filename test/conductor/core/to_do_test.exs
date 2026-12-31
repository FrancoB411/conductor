defmodule Conductor.Core.ToDoTest do
  # conductor#83: one to-do list mechanism, filtered by Role.
  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.DeployFailed
  alias Conductor.Core.Stops
  alias Conductor.Core.ToDo

  doctest ToDo,
    only: [
      capacity: 2,
      deploy: 2,
      put_read: 2,
      sensors: 2,
      key: 1,
      fingerprint_in: 1,
      text: 1,
      unsigned: 2,
      with_links: 2
    ]

  @now ~U[2026-12-04 15:30:00Z]

  defp stop(card, cause, minutes_ago, delayed_at \\ nil),
    do: %{
      card: card,
      cause: cause,
      began_at: DateTime.add(@now, -minutes_ago * 60),
      delayed_at: delayed_at
    }

  test "Zero: no open Stop gives two empty lists" do
    assert ToDo.for_role([], :owner, @now) == []
    assert ToDo.for_role([], :tech_lead, @now) == []
  end

  # conductor#650: each item names the one Actor who ends its Stop, and the lists follow it alone.
  test "The Owner's list holds only the Delays that the Owner ends, the oldest first" do
    open = [
      stop("conductor#2", "owner-decision", 40, @now),
      stop("conductor#1", "owner-decision", 50, @now),
      stop("conductor#4", "ci-failed", 20, @now),
      stop("conductor#3", "owner-decision", 5)
    ]

    assert [first, second] = ToDo.for_role(open, :owner, @now)

    assert {first.card, first.waits_on, first.ender, first.time_left} ==
             {"conductor#1", "waiting on the Owner", "owner", -1200}

    assert {second.card, second.cause} == {"conductor#2", "owner-decision"}
  end

  test "The TechLead's list holds every other Stop, the least time left first, no budget last" do
    open = [
      stop("conductor#1", "session-not-ended", 60),
      stop("conductor#2", "ci-running", 5),
      stop("conductor#3", "ci-failed", 10),
      stop("conductor#4", "engineer-not-started", 30, @now),
      stop("conductor#5", "owner-decision", 50, @now)
    ]

    assert [
             %{card: "conductor#4", time_left: -1200, ender: "tech-lead"},
             %{card: "conductor#3", time_left: 300, ender: "tech-lead"},
             %{card: "conductor#2", time_left: 1500, ender: "ci"},
             %{card: "conductor#1", time_left: nil}
           ] = ToDo.for_role(open, :tech_lead, @now)
  end

  # A Card has one open Stop at most (the unique index of the stops table), so the Owner's list holds one Delay for each
  # Card at most, and never more Delays than Cards.
  # conductor#199: the item of a spec-invalid Stop holds its text, which names each rule the Card's text breaks.
  test "each item holds the text of its Stop, nil for none" do
    text = ~s(The Card's text breaks these rules: Scenario "One" has no Then step.)

    # conductor#122: a spec-invalid Stop has a budget of 30 minutes, as ci-running has.
    open = [
      Map.put(stop("conductor#1", "spec-invalid", 10), :text, text),
      stop("conductor#2", "ci-running", 5)
    ]

    assert [
             %{
               card: "conductor#1",
               cause: "spec-invalid",
               waits_on: "Card spec invalid",
               text: ^text,
               time_left: 1200
             },
             %{card: "conductor#2", text: nil}
           ] = ToDo.for_role(open, :tech_lead, @now)
  end

  test "Many: the Owner's list holds no more Delays than Cards, and no Card twice" do
    open = for n <- 1..20, do: stop("conductor##{n}", "engineer-not-started", 15 + n, @now)
    list = ToDo.for_role(open, :owner, @now)

    assert length(list) <= length(Enum.uniq_by(open, & &1.card))
    assert Enum.uniq_by(list, & &1.card) == list
  end

  # conductor#777: the item of a red master in the prompt of the TechLead, and its key.
  test "a red master is one line of the list, and each red commit is a new item" do
    commits = [
      %{sha: "b2", ci: "failure", failed: ["PR QA / suite (push)"], card: "conductor#2"},
      %{sha: "a1", ci: "success", failed: [], card: nil}
    ]

    assert [item] = ToDo.red_master(%{"conductor" => commits}, :tech_lead)
    assert ToDo.key(item) == "master-red b2"

    assert ToDo.text([Map.put(item, :new, true)]) ==
             "1. NEW CI failed on master of conductor at commit b2: PR QA / suite (push). " <>
               "Merged since the last green master: conductor#2."
  end

  # conductor#213: the TechLead's item of a failed Deploy shows no secret of the build log.
  test "a log tail with a secret gives an item with the secret redacted" do
    failed = %DeployFailed{
      commit: "3f2a9c1",
      step: "smoke test",
      error: "the smoke test failed: its page answered HTTP 500 for token=abc123",
      log_tail: """
      SECRET_KEY_BASE=Zm9vYmFyYmF6 PORT=4012
      [info] GET /api/queries/to_do Authorization: Bearer eyJhbGciOi.payload.sig
      ** (Req.TransportError) https://dendral-tech-lead:pa55w0rd@gitea:3000/api failed
      export GITEA_TOKEN="read-x9y8z7"
      """
    }

    assert [item] = ToDo.deploy(failed, :tech_lead)
    assert %{card: nil, cause: "deploy-failed", commit: "3f2a9c1", step: "smoke test"} = item

    for secret <- ~w(abc123 Zm9vYmFyYmF6 eyJhbGciOi pa55w0rd read-x9y8z7),
        do: refute(item.error <> item.log_tail =~ secret, "the item shows #{secret}")

    # The text around each secret stays, so the TechLead still reads what failed.
    assert item.log_tail =~ "PORT=4012"
    assert item.log_tail =~ "Authorization: [REDACTED]"

    assert item.log_tail =~
             "(Req.TransportError) https://dendral-tech-lead:[REDACTED]@gitea:3000/api failed"

    assert item.error =~ "HTTP 500 for token=[REDACTED]"
  end

  test "the Owner's list holds no failed Deploy, and no failed Deploy gives no item" do
    assert ToDo.deploy(%DeployFailed{commit: "3f2a9c1", step: "build"}, :owner) == []
    assert ToDo.deploy(%DeployFailed{}, :tech_lead) == []
    assert ToDo.deploy(nil, :tech_lead) == []
  end

  # conductor#205: two failed reads in a row make a pull Sensor unreachable, and one read that ends makes it reachable.
  describe "the unreachable Sensors" do
    alias Conductor.Core.Facts.SensorRead

    defp owner_sensors(results) do
      results
      |> Enum.reduce(%{}, fn {sensor, result}, reads ->
        ToDo.put_read(reads, %SensorRead{sensor: sensor, result: result})
      end)
      |> ToDo.sensors(:owner)
      |> Enum.map(& &1.sensor)
    end

    test "one failed read leaves a Sensor off the Owner's list" do
      assert owner_sensors(board: :timeout) == []
    end

    test "one good read after two failures makes the Sensor reachable again" do
      assert owner_sensors(board: :timeout, board: :error) == [:board]
      assert owner_sensors(board: :timeout, board: :error, board: :ok) == []
    end

    test "a good read between two failures starts the count again" do
      assert owner_sensors(board: :error, board: :ok, board: :error) == []
    end

    test "each Sensor has its own count, and the list names each unreachable Sensor once" do
      results = [
        board: :error,
        engineers: :error,
        board: :error,
        git_host: :ok,
        engineers: :timeout,
        board: :error
      ]

      assert owner_sensors(results) == [:board, :engineers]
    end
  end

  # conductor#669, conductor#782: only the TechLead ends a capacity signal, so only the TechLead's list holds it.
  describe "the capacity signals" do
    alias Conductor.Core.ToDoReads

    @kept %{
      "server disk /" => %{state: :ok, words: "server disk / at 10% of 85%"},
      "server memory" => %{state: :warn, words: "server memory at 70% of 85%"},
      "server swap" => %{state: :over, words: "server swap at 80% of 50%"}
    }

    test "Many: the TechLead's list holds the signal near its budget and the one past it, each once" do
      assert [
               %{card: nil, cause: "capacity", signal: "server memory", state: :warn},
               %{card: nil, cause: "capacity", signal: "server swap", state: :over}
             ] = ToDo.capacity(@kept, :tech_lead)

      assert ToDo.capacity(@kept, :owner) == []
    end

    test "a signal with no data is on the TechLead's list only" do
      kept = %{
        "server processors data" => %{
          state: :no_data,
          words: "the metrics store has no data of server processors"
        }
      }

      assert [%{waits_on: "the metrics store has no data of server processors"}] =
               ToDo.capacity(kept, :tech_lead)

      assert ToDo.capacity(kept, :owner) == []
    end

    test "Zero: no signal gives two empty lists" do
      assert ToDo.capacity(%{}, :owner) == []
      assert ToDo.capacity(%{}, :tech_lead) == []
    end

    test "Conductor types a warning into the TechLead's session once, and a warning not read never reaches the Owner" do
      items = ToDo.capacity(Map.delete(@kept, "server swap"), :tech_lead)
      line = %{hook: "Stop", at: @now, list: nil}

      {reads, [changed], []} = ToDoReads.clock(ToDoReads.new(), items, line, {@now, 600})
      assert changed.text == "1. NEW server memory at 70% of 85%."

      # An hour later the TechLead still did not read it, and its value moved.
      later = DateTime.add(@now, 3600)
      moved = [%{hd(items) | waits_on: "server memory at 71% of 85%"}]
      assert {reads, [], []} = ToDoReads.clock(reads, moved, line, {later, 600})
      assert ToDoReads.owner_items(reads, later, 600) == []
    end

    # conductor#782: a full disk must reach the Owner when the TechLead is gone, also after a read of its warning.
    test "a signal past its budget that nobody reads reaches the Owner once, also when the TechLead read its warning" do
      warned = %{"server disk /" => %{state: :warn, words: "server disk / at 70% of 85%"}}
      full = %{"server disk /" => %{state: :over, words: "server disk / at 90% of 85%"}}
      [warning] = ToDo.capacity(warned, :tech_lead)
      items = ToDo.capacity(full, :tech_lead)

      reads = ToDoReads.restore(ToDoReads.new(), [ToDo.key(warning)])
      assert {reads, [], []} = ToDoReads.clock(reads, items, nil, {@now, 600})

      late = DateTime.add(@now, 600)

      assert {reads, [], [{%{signal: "server disk /"}, @now}]} =
               ToDoReads.clock(reads, items, nil, {late, 600})

      assert [
               %{
                 cause: "not-acknowledged",
                 signal: "server disk /",
                 text: "The TechLead did not see this: server disk / at 90% of 85%"
               }
             ] = ToDoReads.owner_items(reads, late, 600)

      assert {_reads, [], []} = ToDoReads.clock(reads, items, nil, {DateTime.add(late, 60), 600})
    end
  end

  describe "the fingerprint of the TechLead's list (conductor#275)" do
    test "Zero, One, Many: the same items give the same fingerprint" do
      items =
        ToDo.for_role(
          [stop("conductor#1", "ci-failed", 5), stop("conductor#2", "engineer-not-started", 2)],
          :tech_lead,
          @now
        )

      assert ToDo.fingerprint(items) == ToDo.fingerprint(items)
      assert ToDo.fingerprint([]) =~ ~r/\Av1:[0-9a-f]{64}\z/
      assert ToDo.fingerprint([hd(items)]) != ToDo.fingerprint(items)
    end

    test "The time left does not change it, and a Stop that starts again does" do
      [item] = ToDo.for_role([stop("conductor#1", "ci-failed", 5)], :tech_lead, @now)
      later = %{item | time_left: 0}
      assert ToDo.fingerprint([item]) == ToDo.fingerprint([later])

      again = %{item | since: DateTime.add(item.since, 60)}
      assert ToDo.fingerprint([item]) != ToDo.fingerprint([again])
      assert ToDo.fingerprint([item]) != ToDo.fingerprint([%{item | cause: "ci-running"}])
    end

    test "A failed Deploy has a key of its commit" do
      [deploy] = ToDo.deploy(%DeployFailed{commit: "abc", step: "build", error: "e"}, :tech_lead)
      assert ToDo.key(deploy) == "deploy-failed abc"

      assert ToDo.text([Map.put(deploy, :new, true)]) =~
               "NEW a failed Deploy of Conductor at commit abc"
    end
  end

  describe "the text of the TechLead's list (conductor#275, conductor#329)" do
    test "Many: one numbered block for each item, a blank line between blocks, NEW before each item marked new" do
      [one, two] =
        ToDo.for_role(
          [stop("conductor#1", "ci-failed", 5), stop("conductor#2", "engineer-not-started", 2)],
          :tech_lead,
          @now
        )

      # The TechLead's list puts the least time left first: engineer-not-started, then ci-failed.
      text =
        ToDo.text([
          Map.merge(one, %{text: "line one\nline two", new: false}),
          Map.put(two, :new, true)
        ])

      assert [first, second] = String.split(text, "\n\n")

      assert first ==
               "1. conductor#2 Engineer did not start (engineer-not-started), 8 min left:\nline one\nline two"

      assert second == "2. NEW conductor#1 CI failed (ci-failed), 10 min left."
    end

    test "Boundaries: a long Stop text is cut, and a Wait with no budget says so" do
      [item] = ToDo.for_role([stop("conductor#1", "session-not-ended", 5)], :tech_lead, @now)
      text = ToDo.text([%{item | text: String.duplicate("x", 1000)}])
      assert text =~ "no time budget"
      assert String.length(text) < 400
    end

    test "A Stop text with blank lines keeps no blank line, so a blank line always ends a block" do
      [item] = ToDo.for_role([stop("conductor#1", "ci-failed", 5)], :tech_lead, @now)
      text = ToDo.text([%{item | text: "  Red\r\n\n\n  log  \n"}])
      assert text == "1. conductor#1 CI failed (ci-failed), 10 min left:\nRed\nlog"
    end

    # dendral/conductor#505: the TechLead gives the Owner the link that the list names, so it opens on any device.
    test "Each block of a Card names the link of the Card's page after the Card, and a NEW mark stays first" do
      # The TechLead's list puts the least time left first: harness#2, then conductor#1.
      [harness, conductor] =
        ToDo.for_role(
          [stop("conductor#1", "ci-failed", 5), stop("harness#2", "engineer-not-started", 2)],
          :tech_lead,
          @now
        )

      text =
        ToDo.text([harness, Map.merge(conductor, %{text: "conductor#3 blocks it", new: true})])

      linked =
        ToDo.with_links(
          text,
          &"https://git.dendral.net/dendral/#{String.replace(&1, "#", "/issues/")}"
        )

      assert linked ==
               "1. harness#2 (https://git.dendral.net/dendral/harness/issues/2) Engineer did not start (engineer-not-started), 8 min left." <>
                 "\n\n2. NEW conductor#1 (https://git.dendral.net/dendral/conductor/issues/1) CI failed " <>
                 "(ci-failed), 10 min left:\nconductor#3 blocks it"
    end

    test "A failed Deploy puts its error on the next lines" do
      [deploy] =
        ToDo.deploy(%DeployFailed{commit: "abc", step: "build", error: "mix\nfailed"}, :tech_lead)

      assert ToDo.text([deploy]) ==
               "1. a failed Deploy of Conductor at commit abc, step build:\nmix\nfailed"
    end
  end

  test "The item of the Owner's list for an item that the TechLead did not see (conductor#275)" do
    [item] = ToDo.for_role([stop("conductor#1", "ci-failed", 5)], :tech_lead, @now)
    owner = ToDo.not_acknowledged(item, @now)
    assert %{card: "conductor#1", cause: "not-acknowledged", since: @now} = owner
    assert owner.text =~ "The TechLead did not see this"
  end

  # conductor#760: a comment with a marker that Conductor did not sign.
  test "Many: each unsigned comment has its own key, needs the TechLead, and names itself in the list" do
    items = ToDo.unsigned(%{"c#2" => [9], "c#1" => [7, 8]}, :tech_lead)

    assert Enum.map(items, &ToDo.key/1) ==
             ["unsigned-comment c#1/7", "unsigned-comment c#1/8", "unsigned-comment c#2/9"]

    assert Enum.all?(items, &Stops.needs_action?/1)

    assert ToDo.text([Map.put(hd(items), :new, true)]) =~
             "1. NEW the comment 7 on c#1 holds a marker"

    assert %{comment: "c#1/7", card: nil} = ToDo.not_acknowledged(hd(items), @now)
  end
end
