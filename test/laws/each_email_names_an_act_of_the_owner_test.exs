defmodule Conductor.Laws.EachEmailNamesAnActOfTheOwnerTest do
  @moduledoc """
  The laws of conductor#782 for the emails to the Owner, the Command `report_delay` of the CommandPicker:

  - **EachEmailNamesAnActOfTheOwner:** for any Event, a picked email comes from a cause that the Owner ends, and its
    first line names the act that ends it. No other function of the CommandPicker picks an email. A new function of it
    must join the list of this test.
  - **OneEmailForEachQuestion:** for any order of changes of one Card, Conductor sends at most one email for the same
    question in 24 hours, and none is lost: each question sends its email when it had none in the last 24 hours. The
    question stays the same while the Engineer's last message, the label and the Stop change.
  - **OneAlertInSixHours:** for any reads and any items of the TechLead's list, and any restarts, two emails that say that
    the TechLead does not answer come at least 6 hours apart. An item that stays unread is in one of them.

  `CommandPicker.show/1` is outside `pick/1`, so Lynx does not translate it, and Lean checks no proof of these laws: the
  property tests are the laws. The default `mix test` runs them.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.DependenciesChanged
  alias Conductor.Core.Events.InputChanged
  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Core.Facts.Dependencies
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Stops
  alias Conductor.Core.ToDoReads
  alias Conductor.LawCases

  @card "conductor#782"
  @t0 ~U[2026-12-26 15:00:00Z]
  @day 24 * 3600

  @dependencies %Dependencies{
    cards: %{},
    milestone: %{title: "v1", state: "open", open: 0, closed: 0, url: ""}
  }

  # The Event of each function of the CommandPicker that reads plain fields, with `:text` for any text.
  @of_text %{
    report: %InputChanged{card: @card, key: :text, text: :text},
    back: %{card: @card, to: :build, head: :text, reason: :text},
    notify: %{card: @card, key: :text, input: "comment", detail: :text},
    post: %{card: @card, head: :text, checks: [], hash: :text, warning: :text},
    redraw: %DependenciesChanged{dependencies: @dependencies},
    stop: %WorkEnded{card: @card, why: :done, engineer?: true},
    unlabel: %{card: @card, ended: :text},
    start_tech_lead: %{since: :text},
    tell_tech_lead: %{fingerprint: :text, count: 1, text: :text, at: :text},
    close: %{card: @card, epic: :text, head: :text}
  }

  @causes Map.keys(Application.compile_env!(:conductor, [Stops, :budgets]))
  @fixes [
    nil,
    :merge_pull_request,
    :review_code,
    :find_shortcuts,
    :notify_engineer,
    :fresh_start,
    :tell_engineer,
    :update_branch
  ]

  #   Rule: Each email names an act that only the Owner can do
  #     Given any Event of the StateKeeper
  #     When the CommandPicker picks an email from it
  #     Then the Owner is the Actor who ends its cause, and the email names the act
  property "EachEmailNamesAnActOfTheOwner: only a Stop that the Owner ends sends an email, and it names the act" do
    check all(event <- stop_changed(), max_runs: LawCases.max_runs(2_000)) do
      for %{command: :report_delay} = email <- CommandPicker.show(event) do
        assert Stops.ender(%{cause: event.cause}) == "owner", inspect(event)
        assert event.change in [:delayed, :not_acknowledged], inspect(event)
        assert email.act |> String.split("\n") |> hd() |> String.trim() != "", inspect(event)
      end

      # No alert of the Owner is lost.
      if event.change == :delayed and event.ender == "owner",
        do: assert([%{command: :report_delay}] = CommandPicker.show(event))
    end
  end

  property "EachEmailNamesAnActOfTheOwner: no other function of the CommandPicker picks an email" do
    check all(events <- fixed_map(other_events()), max_runs: LawCases.max_runs(500)) do
      for {function, event} <- events,
          command <- apply(CommandPicker, function, [event]),
          do: refute(command.command == :report_delay, inspect({function, event}))
    end
  end

  test "the law knows each function that picks Commands from one Event" do
    pickers = for {name, 1} <- CommandPicker.__info__(:functions), do: name
    assert Enum.sort(pickers) == Enum.sort([:show | Map.keys(other_events())])
  end

  #   Rule: One email for each question of a Card in 24 hours
  #     Given any order of changes of one Card that waits on the Owner
  #     When Conductor picks its emails
  #     Then the same question gives at most one in 24 hours, and a new question gives its own
  property "OneEmailForEachQuestion: any order of changes gives one email for each question in 24 hours" do
    check all(
            changes <- list_of({integer(1..(16 * 3600)), question(), noise()}, max_length: 30),
            max_runs: LawCases.max_runs(2_000)
          ) do
      {_at, sent, asked} =
        Enum.reduce(changes, {0, [], []}, fn {gap, question, noise}, {at, sent, asked} ->
          at = at + gap
          [email] = CommandPicker.show(delay(question, noise, length(asked)))
          sent = if dropped?(email, at, sent), do: sent, else: [{email, question, at} | sent]
          {at, sent, [{question, at} | asked]}
        end)

      for {email, question, at} <- sent,
          {other, ^question, before} <- sent,
          before < at,
          do: assert(at - before >= @day, inspect({email, other}))

      for {question, at} <- asked do
        day = (at - @day)..at
        told? = Enum.any?(sent, fn {_email, of, t} -> of == question and t in day end)
        assert told?, "no email for #{inspect(question)} at #{at}"
      end
    end
  end

  #   Rule: At most one email in 6 hours says that the TechLead does not answer
  property "OneAlertInSixHours: two alerts come 6 hours apart, and an unread item is in one of them" do
    check all(
            steps <-
              list_of({integer(1..(2 * 3600)), list_of(integer(1..4), max_length: 4), boolean()},
                min_length: 1,
                max_length: 40
              ),
            max_runs: LawCases.max_runs(1_000)
          ) do
      {_at, _reads, alerts} =
        Enum.reduce(steps, {0, ToDoReads.new(), []}, fn {gap, cards, restart?}, state ->
          {at, reads, alerts} = state
          at = at + gap

          # After a restart Conductor knows only what its Action log tells: the time of the last alert.
          last = List.first(alerts)

          reads =
            if restart?, do: ToDoReads.told(ToDoReads.new(), last && later(last)), else: reads

          items = for n <- Enum.uniq(cards), do: item(n)
          {reads, _changed, late} = ToDoReads.clock(reads, items, nil, {later(at), 600})
          {at, reads, if(late == [], do: alerts, else: [at | alerts])}
        end)

      for {next, before} <- Enum.zip(alerts, Enum.drop(alerts, 1)),
          do: assert(next - before >= 6 * 3600, inspect(alerts))

      # One item stays unread from now on: 6 hours and 10 minutes later at most, an alert named it.
      ends = Enum.map(1..40, &(&1 * 600))
      reads = ToDoReads.told(ToDoReads.new(), @t0)

      {_reads, named} =
        Enum.reduce(ends, {reads, []}, fn at, {reads, named} ->
          {reads, _changed, late} = ToDoReads.clock(reads, [item(9)], nil, {later(at), 600})
          {reads, named ++ late}
        end)

      assert [{%{card: "conductor#9"}, _joined}] = named
    end
  end

  # ObanUniqueJob, as Oban's unique jobs hold it: a kept job of the same Command and fingerprint drops a repeat for
  # `once_in` seconds (test/conductor/runtime/oban_unique_job_test.exs).
  defp dropped?(email, at, sent),
    do:
      Enum.any?(sent, fn {kept, _question, t} ->
        kept.fingerprint == email.fingerprint and at - t < email.once_in
      end)

  # What a Card of the Owner waits on: one dialog, by the minute it opened, an Owner step, or the merge.
  defp question do
    one_of([
      map(integer(1..3), &{:dialog, &1}),
      map(
        member_of(["OWNER STEP: make a", "OWNER STEP: make a\nOWNER STEP: make b"]),
        &{:step, &1}
      ),
      constant(:merge)
    ])
  end

  # What changes while the Card waits on the same question: the last message, the label and the Stop's text.
  defp noise,
    do:
      fixed_map(%{
        said: member_of([nil, "PR open.", "I changed nothing."]),
        label_off: member_of([nil, @card]),
        text: member_of([nil, "Done."])
      })

  # The Event of the Delay of a new Stop, the `n`th, of a Card that waits on `question`.
  defp delay(question, noise, n, cause \\ "owner-decision") do
    open = %{card: @card, cause: cause, text: noise.text, began_at: later(n)}

    %StopChanged{
      card: @card,
      stop: n + 1,
      change: :delayed,
      cause: open.cause,
      ender: Stops.ender(open),
      act: Stops.act(open, view(question, noise)),
      comment: Stops.alert(open)
    }
  end

  defp view({:dialog, minute}, noise) do
    dialog = %Engineer{
      card: @card,
      session: @card,
      hook: "Notification",
      at: later(minute * 60),
      text: "Claude needs your permission to use Bash"
    }

    %{view(:merge, noise) | engineer: dialog}
  end

  defp view({:step, step}, noise),
    do: %{view(:merge, noise) | owner_step: step, irreversible?: false}

  defp view(:merge, noise),
    do: %{
      engineer: %Engineer{card: @card, session: @card, hook: "Stop", at: @t0, text: noise.said},
      owner_step: nil,
      irreversible?: true,
      label_off: noise.label_off
    }

  defp item(n),
    do: %{
      card: "conductor##{n}",
      stop: n,
      cause: "ci-failed",
      waits_on: "CI failed",
      text: nil,
      since: @t0,
      delayed_at: nil,
      time_left: 600
    }

  defp later(seconds), do: DateTime.add(@t0, seconds)

  # Any `StopChanged`, as `StateKeeper.StopWrites` and `StateKeeper.ToDoRecorder` build it.
  defp stop_changed, do: one_of([of_stop(), map(list_of(integer(1..9), length: 1..3), &unread/1)])

  defp of_stop do
    gen all(
          cause <- member_of(@causes),
          change <- member_of([:shown, :delayed, :ended]),
          question <- question(),
          noise <- noise()
        ) do
      %{delay(question, noise, 0, cause) | change: change}
    end
  end

  # The alert of the unread items `late` of the TechLead's list.
  defp unread(late) do
    event = %StopChanged{card: "tech-lead", stop: nil, change: :not_acknowledged, at: "t"}
    struct!(event, ToDoReads.alert(for n <- late, do: {item(n), @t0}))
  end

  # An Event of each other function of the CommandPicker.
  defp other_events do
    changed = card_changed()

    Map.merge(
      %{pick: changed, update: changed, admit: build_queue()},
      Map.new(@of_text, fn {picker, event} -> {picker, map(text(), &event_of(event, &1))} end)
    )
  end

  defp text, do: string(:alphanumeric, min_length: 1, max_length: 8)

  # `event` with `text` in each field that holds `:text`.
  defp event_of(%module{} = event, text),
    do: struct!(module, event |> Map.from_struct() |> event_of(text))

  defp event_of(event, text),
    do: Map.new(event, fn {key, value} -> {key, if(value == :text, do: text, else: value)} end)

  defp build_queue,
    do:
      fixed_map(%{
        waiting: list_of(text(), max_length: 3),
        running: integer(0..3),
        limit: integer(1..3),
        merging: constant([])
      })

  defp card_changed do
    fields = %{
      stage: member_of([:draft, :build, :review, :done]),
      column: member_of(["Draft", "Build", "Review", "Done", nil]),
      fix: member_of(@fixes),
      fingerprint: one_of([constant(nil), text()]),
      head: one_of([constant(nil), text()]),
      failed_commits: list_of(text(), max_length: 3)
    }

    map(fixed_map(fields), &struct!(CardChanged, Map.put(&1, :card, @card)))
  end
end
