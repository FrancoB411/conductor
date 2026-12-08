defmodule Conductor.Features.Conductor343Test do
  # dendral/conductor#343: each time that Conductor writes for a person, the Delay comment, its email and the TechLead's
  # to-do list, shows in the Owner's time zone (`owner_time_zone` in config/config.exs), not in UTC.
  #
  # A Delay runs as Conductor saves it: `Conductor.Core.Stops.alert/1` writes the comment, and the ReportDelay Command
  # writes it on the test GitHost (test/support/adapters/git_host/fake.ex) and sends the email to the test flow of the
  # Activepieces Adapter. The to-do list is the `ToDoChanged` Event of `Conductor.Core.ToDoReads` at a fixed time, the
  # Event whose time `TellTechLead` types into the TechLead's session.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test GitHost is a named process, and the test flow changes the config of the Activepieces Adapter.
  use Cabbage.Feature, async: false, file: "conductor-343.feature"

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.ReportDelay
  alias Conductor.Core.Events.ToDoChanged
  alias Conductor.Core.Stops
  alias Conductor.Core.ToDoReads
  alias Conductor.Scope

  @card "conductor#343"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    Fake.add_card(@card)
    :ok
  end

  defgiven ~r/^the owner time zone America\/New_York\z/, _, _ do
    assert Application.get_env(:conductor, :owner_time_zone) == "America/New_York"
    :ok
  end

  # Scenarios: The Delay email shows Eastern time, and Summer time

  defgiven ~r/^a Stop that began at (?<began>\S+ \S+) UTC\z/, %{began: began}, _ do
    {:ok, began_at, 0} = DateTime.from_iso8601(began <> ":00Z")
    {:ok, %{began_at: began_at}}
  end

  defwhen ~r/^Conductor saves its Delay\z/, _, %{began_at: began_at} do
    comment = Stops.alert(%{cause: "ci-running", began_at: began_at})

    Flow.with_flow(fn ->
      assert ReportDelay.run(Scope.system(), %{card: @card, text: comment}) == :ok
    end)

    assert {:ok, [^comment]} = Fake.comments(@card)
    assert_received {:alert_flow_got, %{"text" => email}}
    {:ok, %{comment: comment, email: email}}
  end

  defthen ~r/^the comment and the email say "(?<words>[^"]+)"\z/,
          %{words: words},
          %{comment: comment, email: email} do
    assert comment =~ words
    assert email =~ words
    refute comment =~ "UTC"
  end

  defthen ~r/^the text says "(?<words>[^"]+)"\z/, %{words: words}, %{
    comment: comment,
    email: email
  } do
    assert comment =~ words
    assert email =~ words
  end

  # Scenario: The to-do list shows Eastern time

  defwhen ~r/^the TechLead reads its to-do list at (?<at>\S+ \S+) UTC\z/, %{at: at}, _ do
    {:ok, now, 0} = DateTime.from_iso8601(at <> ":00Z")

    item = %{
      card: @card,
      stop: 1,
      cause: "ci-failed",
      waits_on: "CI failed",
      text: nil,
      since: now,
      delayed_at: nil,
      time_left: 600
    }

    stop = %{hook: "Stop", at: DateTime.add(now, -10), list: nil}

    assert {_reads, [%ToDoChanged{} = event], []} =
             ToDoReads.clock(ToDoReads.new(), [item], stop, {now, 600})

    {:ok, %{event: event}}
  end

  defthen ~r/^the list says "(?<words>[^"]+)"\z/, %{words: words}, %{event: event} do
    assert event.at == words
  end
end
