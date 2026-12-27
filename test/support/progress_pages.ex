defmodule ConductorWeb.ProgressPages do
  @moduledoc """
  Saves the Progress page (conductor#182) in each data state of its approved design (`test/visual/designs/README.md`):
  empty, one, short, long and error. The real LiveView draws each page (`ConductorWeb.ProgressLive.render/1`) from
  what its Queries would give in that state, put into the words of its parts by `ConductorWeb.ProgressRows`, so the
  picture shows the built page, not a copy of it. Each page loads the app's stylesheet, so a browser opens it with no
  server of Conductor: the static server of `test/visual/serve.mjs` serves it next to the story pages of
  `Conductor.StoryPages`. `test/visual/progress.spec.mjs` takes the pictures.

  Run it after `Conductor.StoryPages.save/0`, which empties the folder. It lives in the boundary of the pages, as its
  name says, since it draws a page that the pages do not export.
  """

  alias ConductorWeb.ProgressRows

  # The time of the last Clock Fact of each state: Mon 2026-12-07, 4:12 PM EST.
  @now ~U[2026-12-07 21:12:00Z]

  # The Cards done on each of the 29 full days before today: 13 a day in one week, then 24 a day in the last.
  @counts [9, 12, 7, 15, 18, 11, 6, 14, 17, 21, 13, 10, 16, 19, 12] ++
            [11, 14, 9, 16, 12, 15, 14] ++ [19, 22, 27, 24, 31, 20, 25]

  @doc "The folder of the saved pages: the folder of the story pages (`Conductor.StoryPages.out/0`)."
  def out, do: Path.expand("../visual/out/stories", __DIR__)

  @doc "Each data state of the page, in the order of its design: its name, what the page read, and its error."
  def states,
    do: [
      %{state: "empty", read: empty(), error: false},
      %{state: "one", read: one(), error: false},
      %{state: "short", read: short(), error: false},
      %{state: "long", read: long(), error: false},
      %{state: "error", read: short(), error: true}
    ]

  @doc """
  Saves the page of each state as `progress-<state>.html`, with the app's stylesheet, and writes `progress.json`, the
  list of the pages. Gives that list.
  """
  def save do
    # The stylesheet that `mix tailwind conductor` built, at the path that the page loads.
    css = Path.join(out(), "assets/css/app.css")
    File.mkdir_p!(Path.dirname(css))
    File.cp!(Path.expand("../../priv/static/assets/css/app.css", __DIR__), css)

    pages =
      for %{state: state, read: read, error: error} <- states() do
        file = "progress-#{state}.html"
        File.write!(Path.join(out(), file), page(ProgressRows.of(read), error))
        %{state: state, file: file}
      end

    index = %{pages: pages}
    File.write!(Path.join(out(), "progress.json"), Jason.encode!(index))
    index
  end

  @doc """
  Saves `body`, the page as a test's LiveView drew it (`Phoenix.LiveViewTest.render/1`), as `file` next to the pages of
  the states, with the app's stylesheet, so `test/visual/drawer_fits.mjs` opens it in a real browser (conductor#427, conductor#485). Run it
  after `mix tailwind conductor`. Gives `file`.
  """
  def save_page(file, body) do
    css = Path.join(out(), "assets/css/app.css")
    File.mkdir_p!(Path.dirname(css))
    File.cp!(Path.expand("../../priv/static/assets/css/app.css", __DIR__), css)
    File.write!(Path.join(out(), file), html(body))
    file
  end

  # The whole page, as the root layout and the LiveView draw it, on the dark theme, with the first Lane card on top.
  defp page(data, error) do
    top = data.lanes |> Enum.map(& &1.card) |> List.first()

    %{
      flash: %{},
      data: data,
      error: error,
      top: top,
      loaded: true,
      menu_open: false,
      __changed__: nil
    }
    |> ConductorWeb.ProgressLive.render()
    |> Phoenix.LiveViewTest.rendered_to_string()
    |> html()
  end

  defp html(body) do
    """
    <!DOCTYPE html>
    <html lang="en" data-theme="dark">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title>Progress · Conductor</title>
        <link rel="stylesheet" href="/assets/css/app.css" />
      </head>
      <body>#{body}</body>
    </html>
    """
  end

  # What the Queries give in each state, as `ConductorWeb.Progress` reads it.

  defp empty,
    do: %{
      now: @now,
      lanes: [],
      owner: [],
      tech_lead: [],
      roadmap: roadmap([], [], []),
      today: %{period: nil, hours: []},
      days: [],
      capacity: nil
    }

  defp one,
    do: %{
      empty()
      | lanes: [
          lane(182, nil, 12 * 60, "Ran start_engineer: the Owner moved the Card into Build.")
        ],
        owner: [delay(117, "owner-decision", "waiting on the Owner", 130 * 60)],
        tech_lead: [wait(203, "ci-running", "waiting on CI", 5 * 60, 15 * 60)],
        roadmap: roadmap(["conductor#182"], [], []),
        today: today(1),
        days: days([18]),
        capacity: capacity(1)
    }

  defp short,
    do: %{
      one()
      | lanes: [
          lane(46, "ci-running", 18 * 60, "Pushed commit 9b0e7d4: CI runs."),
          lane(182, nil, 12 * 60, "Ran start_engineer: the Owner moved the Card into Build."),
          lane(203, "merge-not-run", 5 * 60, "Posted 14 Check results on commit 3f2a1c0."),
          lane(216, "owner-decision", 26 * 60, "Saved a Delay: the code review asks the Owner."),
          # Two Cards of the build queue, after the running Cards, in Board order (conductor#575).
          lane(231, "engineer-waiting", 7 * 60, nil),
          lane(225, "engineer-waiting", 3 * 60, nil)
        ],
        owner: [
          delay(117, "owner-decision", "waiting on the Owner", 130 * 60),
          delay(46, "guard-refused", "refused by the AI Coding Tool's guard", 48 * 60)
        ],
        tech_lead: [
          wait(203, "ci-running", "waiting on CI", 5 * 60, 15 * 60),
          wait(216, "ci-failed", "CI failed", 26 * 60, 4 * 60)
        ],
        roadmap: roadmap(["conductor#182", "conductor#203"], ["conductor#46"], ["conductor#201"]),
        today: today(4),
        # Conductor saved no measures of Nov 26, and no Card merged on Nov 29.
        days: days(@counts |> List.replace_at(17, nil) |> List.replace_at(20, 0)),
        capacity: capacity(24)
    }

  # The long state: more of each than a screen holds. The Lane on top is the first Card of the roadmap, which 26 Cards
  # wait on, so its tray shows a side of compact Graph cards.
  @long 300..318
  @long_lanes 400..418

  defp long,
    do: %{
      short()
      | lanes: Enum.map(@long_lanes, &long_lane/1),
        owner: @long |> Enum.take(8) |> Enum.map(&long_delay/1),
        tech_lead: @long |> Enum.take(9) |> Enum.map(&long_wait/1),
        roadmap: roadmap(cards(400..428), cards(430..447), cards(450..457)),
        days: days(@counts)
    }

  defp long_lane(n),
    do:
      lane(
        n,
        Enum.at(["ci-running", nil, "ci-failed", "merge-not-run"], rem(n, 4)),
        (n - 390) * 97,
        "Ran review_code on commit c0ffee#{n} again: the TechLead asked to run the check again after a long " <>
          "round of fixes"
      )

  defp long_delay(n), do: delay(n, "no-reason", "stopped", (n - 280) * 300)

  defp long_wait(n),
    do: wait(n, "ci-running", "waiting on CI", (n - 299) * 60, 30 * 60 - (n - 299) * 60)

  defp cards(numbers), do: for(n <- numbers, do: "conductor##{n}")

  # The title of each Card of the states: a long one for every fifth Card, so the parts show how they hold it.
  defp title(n) when rem(n, 5) == 0,
    do:
      "The Owner sees the ranked Ready Cards and why each one is next, with a very long title that wraps to show how a lane card holds it (#{n})"

  defp title(n), do: "The Progress page shows Card #{n}"

  defp lane(n, cause, seconds, line),
    do: %{
      card: "conductor##{n}",
      title: title(n),
      cause: cause,
      words: words(cause),
      delayed?: cause == "owner-decision",
      since: DateTime.add(@now, -seconds),
      seconds: seconds,
      line: line,
      pill: pill(cause),
      total: seconds + 31 * 60,
      eta: eta(cause),
      summary: summary(n),
      pr: if(cause not in [nil, "engineer-waiting"], do: n + 400)
    }

  # The words of each Cause of the states, as `Conductor.Core.Stops.words/1` gives them.
  defp words(nil), do: "working"
  defp words("ci-running"), do: "waiting on CI"
  defp words("ci-failed"), do: "CI failed"
  defp words("merge-not-run"), do: "waiting on the merge"
  defp words("owner-decision"), do: "waiting on the Owner"
  defp words("engineer-waiting"), do: "waiting for an Engineer"

  # The pill of each state, as `Conductor.Core.Stops.pill/1` gives it.
  defp pill(nil), do: {"Working", :moving}
  defp pill("ci-running"), do: {"CI", :machine}
  defp pill("ci-failed"), do: {"CI red", :broke}
  defp pill("merge-not-run"), do: {"Merging", :machine}
  defp pill("owner-decision"), do: {"Owner", :person}
  defp pill("engineer-waiting"), do: {"On deck", :machine}

  # The clock time at which each open Stop spends its time budget, in the Owner's zone; none while the Card works, and
  # none for a Cause with no budget.
  defp eta(nil), do: nil
  defp eta("engineer-waiting"), do: nil
  defp eta(_cause), do: "4:27 PM"

  # The first paragraph of the "Now We Can" of each Card: a long one for every fifth Card.
  defp summary(n) when rem(n, 5) == 0,
    do:
      "The Owner sees the ranked Ready Cards and why each one is next. The ranking reads the dependencies, the age " <>
        "of each Card and the Owner's own order, and the page says which of them moved the Card up (#{n})."

  defp summary(n), do: "The Owner sees what Card #{n} gives, on the top Lane card."

  defp delay(n, cause, words, seconds),
    do: %{
      card: "conductor##{n}",
      stop: n,
      cause: cause,
      waits_on: words,
      text: nil,
      since: DateTime.add(@now, -seconds),
      delayed_at: DateTime.add(@now, -seconds + 600),
      time_left: -1
    }

  defp wait(n, cause, words, seconds, left),
    do: %{delay(n, cause, words, seconds) | delayed_at: nil, time_left: left}

  # The roadmap of the states: the Cards of `one` wait on the first Card of `ready`, and the Cards of `more` wait on the
  # first Card of `ready` and the first Card of `one`.
  defp roadmap(ready, one, more) do
    cards = ready ++ one ++ more
    waits_on = waits_on(ready, one, more)

    milestone = milestone(length(cards))
    own = milestone.title

    %{
      read?: true,
      cards:
        Map.new(
          cards,
          &{&1, %{waits_on: waits_on[&1], waited_by: waited_by(&1, waits_on), milestone: own}}
        ),
      milestones: Map.merge(%{own => milestone}, shipped_milestones(cards)),
      # The Cards of the milestone for its drawer in the Milestones panel (conductor#485): its open Cards and the two
      # closed ones. And the Cards of each shipped milestone for the Shipped panel (conductor#499).
      graphs: Map.merge(%{own => members(cards, waits_on)}, shipped_graphs(cards)),
      other_blockers: %{},
      names: Map.new(cards, &{&1, title(key(&1))}),
      draft: {"Draft", :not_running},
      done: {"Done", :not_running},
      titles: Map.new(cards, &{&1, title(key(&1))}),
      ready: ready,
      one: one,
      more: more
    }
  end

  # The closed milestones of the Shipped panel (conductor#499), with the titles of the Card's scenarios: the first holds
  # 19 Cards in four layers, and the second 5 Cards in a chain. The empty state has none.
  @shipped [
    {"See all commands in dendral CLI", 9, ~U[2026-12-16 18:00:00Z], ~D[2026-12-16],
     [{1, []}] ++
       for(n <- 2..6, do: {n, [1]}) ++
       for(n <- 7..14, do: {n, [rem(n, 5) + 2]}) ++ for(n <- 15..19, do: {n, [n - 8, n - 7]})},
    {"Franco reaches everything from anywhere", 5, ~U[2026-12-12 03:00:00Z], ~D[2026-12-11],
     [{1, []}] ++ for(n <- 2..5, do: {n, [n - 1]})}
  ]

  defp shipped_milestones([]), do: %{}

  defp shipped_milestones(_cards),
    do:
      Map.new(@shipped, fn {title, id, at, on, cards} ->
        {title,
         %{
           milestone(0)
           | id: id,
             title: title,
             state: "closed",
             url: "https://git.example.org/dendral/dendral-cli/milestone/#{id}",
             closed: length(cards)
         }
         |> Map.merge(%{closed_at: at, closed_on: on})}
      end)

  defp shipped_graphs([]), do: %{}

  defp shipped_graphs(_cards),
    do:
      Map.new(@shipped, fn {title, id, _at, _on, cards} ->
        card = &"dendral-cli##{id * 100 + &1}"

        {title,
         Map.new(cards, fn {n, on} ->
           {card.(n), %{title: title(id * 100 + n), open: false, blockers: Enum.map(on, card)}}
         end)}
      end)

  defp members(cards, waits_on) do
    open = Map.new(cards, &{&1, %{title: title(key(&1)), open: true, blockers: waits_on[&1]}})

    closed =
      Map.new(
        ["conductor#1", "conductor#2"],
        &{&1, %{title: title(key(&1)), open: false, blockers: []}}
      )

    Map.merge(open, closed)
  end

  defp waits_on(ready, one, more) do
    first = Enum.take(ready, 1)

    Map.new(ready, &{&1, []})
    |> Map.merge(Map.new(one, &{&1, first}))
    |> Map.merge(Map.new(more, &{&1, first ++ Enum.take(one, 1)}))
  end

  defp milestone(open),
    do: %{
      id: 3,
      title: "Feature parity",
      description: "",
      state: "open",
      url: "https://git.example.org/dendral/conductor/milestone/3",
      open: open,
      closed: 2
    }

  defp waited_by(card, waits_on),
    do: for({other, ons} <- waits_on, card in ons, do: other) |> Enum.sort_by(&key/1)

  defp key(card), do: card |> String.split("#") |> List.last() |> String.to_integer()

  # The 29 full days before today, with the counts of the newest ones; Conductor saved no measures of the others.
  defp days(counts) do
    unsaved = List.duplicate(nil, 29 - length(counts))

    for {cards, i} <- Enum.with_index(unsaved ++ counts),
        do: %{day: Date.add(~D[2026-11-08], i), cards: cards}
  end

  # `count` hours of the tray's window of the ten measures, from the Owner's midnight, the newest last. Each hour is
  # a little better than the one before (conductor#581). No Card merged in the first hour, so its "Build to merge" is
  # not measured.
  defp today(count),
    do: %{
      period: "last-24-hours",
      hours:
        for(
          i <- 1..count,
          do: %{
            at: DateTime.add(~U[2026-12-07 05:00:00Z], (i - 1) * 3600),
            hour: i - 1,
            measures: hour(i)
          }
        )
    }

  defp hour(i), do: speed(i) ++ reliability(i)

  defp speed(i),
    do: [
      measure("cards_merged", "Speed", 2, rem(i, 3) * 1.0),
      measure("queue_wait", "Speed", 3600, 5400 - i * 900),
      measure(
        "build_to_merge",
        "Speed",
        9000,
        if(i == 1, do: :not_measured, else: 3600 * (5 - i))
      ),
      measure("ci_rounds", "Speed", 3, 6 - i * 1.0),
      measure("ci_round_minutes", "Speed", 7, 12 - i * 2.0),
      measure("page_load", "Speed", 2, 0.6 + rem(i, 4) * 0.3)
    ]

  defp reliability(i),
    do: [
      measure("delays", "Reliability", 0, rem(i + 1, 2)),
      measure("change_failure_rate", "Reliability", 0.15, 0.2 - i * 0.02),
      measure("owner_messages_per_card", "Reliability", 1, 2.5 - i * 0.5),
      measure("rule_breaks_per_100", "Reliability", 2, 5.0 - i * 0.6)
    ]

  defp measure(name, goal, target, value),
    do: %{name: name, goal: goal, target: target, value: value}

  # The section Capacity (conductor#732), with `count` hours of values, the newest last. The states show a full CI, a
  # CPU with room, and a server that sends no metrics of its memory.
  defp capacity(count),
    do: %{
      hours: Enum.to_list(17..23) ++ Enum.to_list(0..16),
      charts: [
        chart("ci_places", count, nil, fn i -> min(1.1 + i * 0.15, 3.9) end),
        chart("ci_wait", count, 5, fn i -> max(i - 10, 0) * 1.0 + 1 end),
        chart("cpu_busy", count, 90, fn i -> 48.0 + i end),
        chart("memory_workstation", count, 85, fn i -> 42.0 + rem(i, 5) end),
        chart("memory_server", 0, 85, fn _i -> nil end),
        chart("disk_server", count, 85, fn i -> 66.0 + i * 0.1 end)
      ]
    }

  defp chart(name, count, budget, value) do
    first = 24 - count
    values = for i <- 0..23, do: if(i >= first, do: value.(i))

    %{
      name: name,
      values: values,
      states: Enum.map(values, &capacity_state(&1, budget)),
      budget: budget,
      warn_from: budget && budget * 0.8,
      places: 4,
      loading?: false
    }
  end

  defp capacity_state(nil, _budget), do: nil
  defp capacity_state(_value, nil), do: :ok
  defp capacity_state(value, budget) when value > budget, do: :over
  defp capacity_state(value, budget) when value >= budget * 0.8, do: :warn
  defp capacity_state(_value, _budget), do: :ok
end
