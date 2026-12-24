defmodule Conductor.Features.Conductor733Test do
  # dendral/conductor#733: the tile "Cards done per day" draws the Cards merged on each of the last 30 days.
  # The steps write the saved days as the StateKeeper writes them, and the merges of today on the test GitHost. Then the
  # real Measures Sensor runs at a fixed time, and the Owner opens the page through the real Endpoint. Each Then step
  # reads the tile by its element ids and its data attributes. test/visual/progress.spec.mjs checks its look.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper and the test GitHost are named processes.
  use Cabbage.Feature, async: false, file: "conductor-733.feature"

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]
  use Conductor.MeasuresWorld

  alias Conductor.BoardActions
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Runtime.StateKeeper.MeasureTable

  @endpoint ConductorWeb.Endpoint

  # 3 PM EST on Wed 2026-12-23 in the Owner's time zone, America/New_York.
  @now ~U[2026-12-23 20:00:00Z]
  @today ~D[2026-12-23]
  @tile "#measure-cards_per_day"

  # The place of Dec 10 in the 30 days, which start on Nov 24.
  @dec_10 16

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _card} = BoardActions.start_board()

    for minutes <- [30, 90, 200],
        do: cards(1) |> hd() |> merged(DateTime.add(@now, -minutes * 60))

    %{conn: build_conn()}
  end

  # Scenario: The last 30 days

  defgiven ~r/^Conductor saved the measures of the last 29 days\z/, _, _ do
    save(fn back -> 10 + rem(back, 5) end)
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, %{conn: conn} do
    {:ok, open(conn)}
  end

  defthen ~r/^the tile "Cards done per day" draws a line over the 30 days\z/, _, %{doc: doc} do
    assert text(doc, @tile) =~ "Cards done per day"
    assert [points] = line(doc)
    assert Enum.map(points, &elem(&1, 0)) == for(i <- 0..29, do: x(i))
    assert doc |> LazyHTML.query("#{@tile} [data-tick]") |> Enum.count() == 30

    labels = for label <- LazyHTML.query(doc, "#{@tile} [data-axis] text"), do: squish(label)
    assert labels == ["Nov 25", "Dec 2", "Dec 9", "Dec 16", "today"]
    :ok
  end

  defthen ~r/^the line to today is dashed, because today is not over\z/, _, %{doc: doc} do
    runs =
      for run <- LazyHTML.query(doc, "#{@tile} [data-run]") do
        {attribute(run, "data-from"), attribute(run, "data-to"),
         attribute(run, "stroke-dasharray") != nil, attribute(run, "data-state")}
      end

    assert runs == [{"0", "28", false, "success"}, {"28", "29", true, "success"}]
    assert text(doc, "#{@tile}-info") =~ "Today is not over, so the line to it is dashed."
    :ok
  end

  defthen ~r/^the count of today is the same as "Merged today"\z/, _, %{doc: doc} do
    assert text(doc, "#merged-today") == "3"
    assert text(doc, "#{@tile}-value") =~ ~r/^3\s*today\z/
    :ok
  end

  # Scenario: The note compares two weeks

  defgiven ~r/^168 Cards got done in the last 7 full days and 91 in the 7 days before\z/, _, _ do
    last = [20, 22, 24, 31, 24, 24, 23]
    before = [13, 12, 14, 10, 16, 13, 13]
    assert {Enum.sum(last), Enum.sum(before)} == {168, 91}
    save(fn back -> Enum.at(last ++ before, back - 1, 5) end)
  end

  defwhen ~r/^the Owner reads the note of the tile\z/, _, %{conn: conn} do
    {:ok, %{note: text(open(conn).doc, "#{@tile}-note")}}
  end

  defthen ~r/^it says "(?<words>[^"]+)"\z/, %{words: words}, %{note: note} do
    assert note =~ words
    :ok
  end

  defthen ~r/^it names the best day and its count\z/, _, %{note: note} do
    # 4 days back from Dec 23.
    assert note =~ "best day Dec 19: 31"
    :ok
  end

  # Scenario: A day with no saved measures

  defgiven ~r/^Conductor has no saved measures for one of the days\z/, _, _ do
    save(fn back -> if Date.add(@today, -back) != ~D[2026-12-10], do: 12 end)
  end

  defthen ~r/^the line has a gap at that day, not a zero\z/, _, %{doc: doc} do
    assert [before, later] = line(doc)
    assert elem(List.last(before), 0) == x(@dec_10 - 1)
    assert elem(hd(later), 0) == x(@dec_10 + 1)
    :ok
  end

  # Scenario: A day with no Card done

  defgiven ~r/^a day with saved measures and no merged Card\z/, _, _ do
    save(fn back -> if Date.add(@today, -back) == ~D[2026-12-10], do: 0, else: 12 end)
  end

  defthen ~r/^the line stands at zero on that day\z/, _, %{doc: doc} do
    assert [points] = line(doc)
    # 0 stands 5 above the foot of the chart, which is 56 high.
    assert Enum.at(points, @dec_10) == {x(@dec_10), 51.0}
    :ok
  end

  # Saves each of the 29 full days before today, with the Cards that `count` gives for the day `back` days ago; a day
  # with nil stays unsaved. Each day has 24 hours, and Conductor keeps the count per hour with 2 decimals.
  defp save(count) do
    for back <- 1..29, cards = count.(back) do
      day = Date.add(@today, -back)
      value = Float.round(cards / 24, 2)
      measure = %{name: "cards_merged", value: value, goal: "Speed", target: 2}
      from = DateTime.new!(day, ~T[05:00:00])
      :ok = MeasureTable.save(Date.to_iso8601(day), from, [measure], @now)
    end

    :ok
  end

  defp open(conn) do
    MeasuresPass.run(@now)
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    %{doc: LazyHTML.from_fragment(render(view))}
  end

  # The stretches of the line of the tile, each as its points `{x, y}`: a gap ends a stretch.
  defp line(doc) do
    [path | _same] = doc |> LazyHTML.query("#{@tile} [data-run]") |> LazyHTML.attribute("d")

    for stretch <- String.split(path, "M", trim: true) do
      for point <- String.split(stretch, " L") do
        [x, y] = point |> String.trim() |> String.split(",")
        {String.to_float(x), String.to_float(y)}
      end
    end
  end

  # The x of the day `i` of the 30, on the chart, which is 300 wide.
  defp x(i), do: Float.round(300 * i / 29, 1)

  defp attribute(node, name), do: node |> LazyHTML.attribute(name) |> List.first()

  defp text(doc, selector), do: doc |> LazyHTML.query(selector) |> squish()

  defp squish(node), do: node |> LazyHTML.text() |> String.split() |> Enum.join(" ")
end
