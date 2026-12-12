defmodule Conductor.Features.Conductor453Test do
  # dendral/conductor#453: the parts of the approved Engineers panel (test/visual/designs/progress-lanes.html) are the
  # function components of ConductorWeb.LaneComponents, each with a story page in storybook/screen/ that the Owner
  # compares with the mockup. The steps open the story pages as the Storybook draws them in the test env, and read the
  # parts with LazyHTML. The visual test (test/visual/stories.spec.mjs) keeps the look of each page at 1440 px and
  # 390 px.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-453.feature"

  alias Conductor.Core.Stops
  alias Conductor.DesignValues
  alias ConductorWeb.Storybook.LaneSamples
  alias Phoenix.ConnTest

  @mockup "test/visual/designs/progress-lanes.html"

  # The color class of each kind of the mockup's status table, and the theme color of the pill of that kind.
  @kinds %{
    "s-working" => {:moving, "text-success"},
    "s-ci" => {:machine, "text-info"},
    "s-blocked" => {:person, "text-warning"},
    "s-stopped" => {:broke, "text-error"},
    "s-draft" => {:not_running, "text-idle"},
    "s-done" => {:not_running, "text-idle"}
  }

  # Scenario: The status pill

  defgiven ~r/^the status table of the approved mockup\z/, _, _ do
    rows =
      for [class, word] <-
            Regex.scan(
              ~r/<tr><td><span class="pill (s-[\w]+)"[^>]*><span class="dot" aria-hidden="true"><\/span>([^<]+)<\/span>/,
              File.read!(@mockup),
              capture: :all_but_first
            ),
          do: {word, class}

    assert length(rows) == 19, "the mockup's status table has 19 states"
    {:ok, %{rows: rows}}
  end

  defwhen ~r/^the Owner opens the story of the status pill\z/, _, _ do
    assert get("/storybook/screen/status_pill").status == 200

    pills =
      for id <- story_states("status_pill") do
        doc = iframe("status_pill", id)
        [pill] = doc |> LazyHTML.query("[data-phx-main] span.rounded-field") |> Enum.to_list()
        {LazyHTML.text(pill) |> String.trim(), classes(pill)}
      end

    {:ok, %{pills: pills}}
  end

  defthen ~r/^it shows one pill per state of the mockup's table, each the same width, its text left-aligned\z/,
          _,
          %{rows: rows, pills: pills} do
    assert Enum.map(pills, &elem(&1, 0)) == Enum.map(rows, &elem(&1, 0))

    for {_word, classes} <- pills do
      assert "w-25" in classes, "each pill has the one width of the theme's scale"
      assert "justify-start" in classes, "the text of each pill starts at its left"
    end

    :ok
  end

  defthen ~r/^the colors follow the five kinds: moving, waiting on a machine, waiting on a person, something broke, not running\z/,
          _,
          %{rows: rows, pills: pills} do
    for {{word, mockup_class}, {_word, classes}} <- Enum.zip(rows, pills) do
      {kind, color} = Map.fetch!(@kinds, mockup_class)
      assert color in classes, "#{word} has the color of #{kind}"
    end

    assert @kinds |> Map.values() |> Enum.map(&elem(&1, 0)) |> Enum.uniq() |> length() == 5
    :ok
  end

  # Scenario: The stacked Lane cards

  defgiven ~r/^four Engineers run, one of them Delayed and one past its ETA\z/, _, _ do
    lanes = LaneSamples.lanes(:usability, &Stops.pill/1)
    assert length(lanes) == 4
    assert Enum.count(lanes, &(&1.timing == :delayed)) == 1
    assert Enum.count(lanes, &(&1.timing == :late)) == 1
    {:ok, %{lanes: lanes}}
  end

  defwhen ~r/^the Owner opens the story of the Lane stack\z/, _, _ do
    assert get("/storybook/screen/lane_stack").status == 200
    {:ok, %{doc: iframe("lane_stack", "usability")}}
  end

  defthen ~r/^the strips line up in columns: number, title preview, total time right-aligned with the ETA, pill\z/,
          _,
          %{doc: doc, lanes: lanes} do
    strips = doc |> LazyHTML.query("article > button") |> Enum.to_list()
    assert length(strips) == length(lanes)

    for strip <- strips do
      # The same four columns in each strip: fixed widths for the number and the time, the rest for the title.
      assert "grid-cols-[calc(var(--spacing)*27)_minmax(0,1fr)_calc(var(--spacing)*37)_auto]" in classes(
               strip
             )

      [number, preview, time, pill] = children(strip)
      assert "font-mono" in classes(number)
      assert "truncate" in classes(preview)
      assert time |> LazyHTML.query("b.text-right") |> Enum.count() == 1
      assert time |> LazyHTML.query(".eta") |> LazyHTML.text() =~ ~r/ETA|waits on/
      assert "w-25" in classes(pill)
    end

    :ok
  end

  defthen ~r/^the Delayed card's ETA is red and the late card's ETA is amber\z/, _, %{
    doc: doc,
    lanes: lanes
  } do
    for %{id: id, timing: timing} <- lanes, timing != :on_time do
      [time] = doc |> LazyHTML.query("[id$='-#{id}'] > button > span[title]") |> Enum.to_list()
      color = if timing == :delayed, do: "[&_.eta]:text-error", else: "[&_.eta]:text-warning"
      assert color in classes(time), "the #{timing} card's ETA has its color"
    end

    :ok
  end

  defthen ~r/^a click on a strip brings that card to the top with its title, now line, description and PR link\z/,
          _,
          %{doc: doc, lanes: lanes} do
    [stack] =
      doc |> LazyHTML.query("[data-phx-main] div.flex-col[id]") |> LazyHTML.attribute("id")

    for lane <- lanes do
      article = LazyHTML.query(doc, "##{stack}-#{lane.id}")
      [click] = article |> LazyHTML.query("button") |> LazyHTML.attribute("phx-click")

      # The press takes the mark of the top card from every card of the stack, and gives it to this one.
      assert Jason.decode!(click) == [
               ["remove_attr", %{"attr" => "data-top", "to" => "##{stack} > article"}],
               ["set_attr", %{"attr" => ["data-top", ""], "to" => "##{stack}-#{lane.id}"}]
             ]

      # The card on top shows its body: the CSS of `data-top` puts it last, over the others, and opens it.
      assert "data-top:order-last" in classes(article)
      [body] = article |> LazyHTML.query("button + div") |> Enum.to_list()
      assert "group-data-top:grid" in classes(body)
      assert body |> LazyHTML.query("h3 a") |> LazyHTML.text() =~ lane.title
      assert LazyHTML.text(body) =~ lane.now
      assert LazyHTML.text(body) =~ lane.description
      assert body |> LazyHTML.query("div a") |> LazyHTML.text() =~ lane.pr
    end

    # The picked Card is on top when the page loads.
    assert doc |> LazyHTML.query("article[data-top]") |> LazyHTML.attribute("id") ==
             ["#{stack}-#{LaneSamples.top(:usability)}"]

    :ok
  end

  # Scenario: The dependency tray of a Card with many dependents

  defgiven ~r/^the top card has 4 done Cards it waits on and 16 Cards that wait on it\z/, _, _ do
    tray = LaneSamples.tray(:parity, &Stops.pill/1)
    waits_on = for {on, waiter} <- tray.edges, waiter == tray.picked.id, do: on
    waited_by = for {on, waiter} <- tray.edges, on == tray.picked.id, do: waiter
    assert {length(waits_on), length(waited_by)} == {4, 16}
    {:ok, %{tray: tray}}
  end

  defwhen ~r/^the Owner opens the story of the tray\z/, _, _ do
    assert get("/storybook/screen/dependency_tray").status == 200
    {:ok, %{doc: iframe("dependency_tray", "many")}}
  end

  defthen ~r/^the milestone bar runs along the tray's top edge, the name left and "14 of 93 closed · 6 running" right\z/,
          _,
          %{doc: doc} do
    [head] =
      doc |> LazyHTML.query("[data-phx-main] div.relative > div.mb-3\\.5") |> Enum.to_list()

    [bar, name, count] = children(head)

    assert LazyHTML.tag(bar) == ["svg"]
    assert ~w(absolute inset-x-0 top-0) -- classes(bar) == []
    assert LazyHTML.text(name) =~ "Feature parity · conductor"
    assert String.trim(LazyHTML.text(count)) == "14 of 93 closed · 6 running"
    assert "justify-self-end" in classes(count)
    :ok
  end

  defthen ~r/^the side with more than 5 Cards shows them compact, with squared arrows from each Card to the Card that waits on it\z/,
          _,
          %{doc: doc} do
    # The 4 Cards on the left and the picked Card keep two lines of title; the 16 Cards on the right are compact.
    assert doc |> LazyHTML.query("p.line-clamp-2") |> Enum.count() == 4 + 1
    assert doc |> LazyHTML.query("p.mt-0\\.5.line-clamp-1") |> Enum.count() == 16

    # Squared: each Card draws a short line across into the gap, and its piece of the one vertical line there, from the
    # middle of the first Card of its side to the middle of the last; the picked Card draws the line from each gap.
    stubs = doc |> LazyHTML.query("span.w-7.bg-muted") |> Enum.count()
    assert stubs == 4 + 16 + 2

    pieces =
      for piece <- ["top-1/2 bottom-0", "inset-y-0", "top-0 bottom-1/2"] do
        selector =
          "span.bg-muted:not(.w-7)." <>
            (piece |> String.replace("/", "\\/") |> String.replace(" ", "."))

        doc |> LazyHTML.query(selector) |> Enum.count()
      end

    assert pieces == [2, 2 + 14, 2],
           "each side has one first piece, its middle pieces and one last piece"

    # The head of each arrow points at the Card that waits: the picked Card, and each Card of the right side.
    assert doc |> LazyHTML.query("svg[viewBox='0 0 10 10']") |> Enum.count() == 1 + 16
    :ok
  end

  # Scenario: No Engineer runs

  defgiven ~r/^no Engineer runs\z/, _, _ do
    {:ok, %{}}
  end

  defwhen ~r/^the Owner opens the story of the empty panel\z/, _, _ do
    # Each part of the panel has its story page, drawn in one column.
    for %{story: story} <- DesignValues.lane_components() do
      name = Path.basename(story, ".story.exs")
      assert get("/storybook/screen/#{name}").status == 200, "the Storybook shows #{name}"
    end

    {:ok, %{doc: iframe("engineers_panel", "empty")}}
  end

  defthen ~r/^it shows "No cards in development"\z/, _, %{doc: doc} do
    panel = LazyHTML.query(doc, "[data-phx-main] section")
    assert LazyHTML.text(panel) =~ "No cards in development"
    assert panel |> LazyHTML.query("article") |> Enum.count() == 0
    :ok
  end

  # The states of a story, in the order of its row of test/visual/designs/README.md.
  defp story_states(story) do
    [%{states: states}] =
      for %{story: file} = row <- DesignValues.lane_components(),
          file =~ "/#{story}.story.exs",
          do: row

    states
  end

  defp iframe(story, state) do
    conn = get("/storybook/iframe/screen/#{story}?variation_id=#{state}")
    assert conn.status == 200, "the Storybook draws #{story} in the state #{state}"
    LazyHTML.from_document(conn.resp_body)
  end

  # The child elements of a node, with no text node.
  defp children(node) do
    node |> LazyHTML.child_nodes() |> Enum.filter(&(LazyHTML.tag(&1) != []))
  end

  defp classes(node), do: node |> LazyHTML.attribute("class") |> List.first("") |> String.split()

  defp get(path), do: ConnTest.dispatch(ConnTest.build_conn(), ConductorWeb.Endpoint, :get, path)
end
