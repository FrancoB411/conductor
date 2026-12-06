defmodule Conductor.Core.ToDoTest do
  # conductor#83: one to-do list mechanism, filtered by Role.
  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.DeployFailed
  alias Conductor.Core.Helpers.Redact
  alias Conductor.Core.ToDo

  doctest ToDo, only: [deploy: 2, put_read: 2, sensors: 2]
  doctest Redact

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

  test "The Owner's list holds only the Delays, the oldest first" do
    open = [
      stop("conductor#2", "ci-failed", 20, @now),
      stop("conductor#1", "no-reason", 30, @now),
      stop("conductor#3", "ci-running", 5)
    ]

    assert [first, second] = ToDo.for_role(open, :owner, @now)
    assert {first.card, first.waits_on, first.time_left} == {"conductor#1", "stopped", -1200}
    assert {second.card, second.cause} == {"conductor#2", "ci-failed"}
  end

  test "The TechLead's list holds the Waits under budget, the least time left first, no budget last" do
    open = [
      stop("conductor#1", "session-not-ended", 60),
      stop("conductor#2", "ci-running", 5),
      stop("conductor#3", "ci-failed", 10),
      stop("conductor#4", "no-reason", 30, @now)
    ]

    assert [
             %{card: "conductor#3", time_left: 300},
             %{card: "conductor#2", time_left: 1500},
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
    open = for n <- 1..20, do: stop("conductor##{n}", "no-reason", 15 + n, @now)
    list = ToDo.for_role(open, :owner, @now)

    assert length(list) <= length(Enum.uniq_by(open, & &1.card))
    assert Enum.uniq_by(list, & &1.card) == list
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
    assert item.log_tail =~ "Bearer [REDACTED]"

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
end
