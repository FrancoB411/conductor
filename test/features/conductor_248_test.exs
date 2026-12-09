defmodule Conductor.Features.Conductor248Test do
  # dendral/conductor#248: the four release screens share one approved design. The screens are whole-page mockups in
  # test/visual/designs/ (its README lists each screen, its data states, its Card and the Owner's approval); the one
  # theme is the daisyUI theme pair of assets/css/app.css; Conductor.DesignValues (test/support/design_values.ex)
  # reads both. The Owner approved the screens before any part became a component (the Card, Implementation Plan,
  # step 2); the parts are ConductorWeb.ScreenComponents, and their story pages are in storybook/screen/.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-248.feature"

  alias Conductor.DesignValues
  alias Conductor.StoryCheck
  alias Phoenix.ConnTest

  @screens ~w(landing.html progress.html board.html controls.html)
  @data_states ~w(empty one short long error)
  @widths [1440, 390]

  # Scenario: The Owner approves the whole screens first (tagged e2e: a real browser opens the screens)

  defgiven ~r/^the screen mockups, started from the Dendral Dashboard's design and daisyUI's ready-made components\z/,
           _,
           _ do
    %{screens: screens, doc: doc} = DesignValues.screens()
    assert Enum.map(screens, & &1.file) == @screens

    for %{file: file} <- screens do
      assert File.exists?(design(file)), "#{file} is in #{DesignValues.designs_dir()}"
    end

    {:ok, %{screens: screens, doc: doc}}
  end

  # The side doc is a private claude.ai page that CI cannot open; it shows the pages of test/visual/designs/. So a real
  # browser opens those pages, each screen in each state at both widths (test/visual/open_designs.mjs). The scenario is
  # tagged e2e: `mix test` leaves it out, and the test job of CI runs it with a browser (`mix test --only e2e`).
  defwhen ~r/^the Owner opens the design side doc\z/, _, %{doc: doc} do
    assert doc =~ ~r{\Ahttps://claude\.ai/(code/)?artifact/[\w-]+\z},
           "the README names the side doc"

    Mix.Task.rerun("tailwind", ["designs"])
    assert System.find_executable("node"), "node is on PATH"

    {output, status} =
      System.cmd("node", [Path.join(DesignValues.designs_dir(), "../open_designs.mjs")],
        stderr_to_stdout: true
      )

    assert status == 0, output
    {:ok, %{pages: output |> String.split("\n", trim: true) |> List.last() |> Jason.decode!()}}
  end

  defthen ~r/^it shows the landing page, the Progress page, the public board and the Controls page as whole pages at 1440 px and 390 px\z/,
          _,
          %{screens: screens, pages: pages} do
    for %{file: file, states: states} <- screens, state <- states, width <- @widths do
      page =
        Enum.find(pages, &(&1["file"] == file and &1["state"] == state and &1["width"] == width))

      assert page, "the browser opened #{file} in the state #{state} at #{width} px"
      assert page["errors"] == [], "#{file}, #{state}, #{width} px: #{inspect(page["errors"])}"
      refute page["overflow"], "#{file}, #{state}, #{width} px is no wider than the window"

      assert page["marks"] >= 1,
             "#{file}, #{state}, #{width} px shows the wing mark of its header"
    end

    assert pages |> Enum.map(& &1["file"]) |> Enum.uniq() == @screens
  end

  defthen ~r/^each page shows its data states: no data, one item, short, long, and error where it applies\z/,
          _,
          %{screens: screens, pages: pages} do
    for %{file: file, states: states} <- screens do
      assert DesignValues.states(File.read!(design(file))) == states,
             "#{file} shows the states its row names"

      if file in ~w(progress.html board.html) do
        assert @data_states -- states == [],
               "#{file} shows no data, one item, short, long and error"
      end
    end

    for %{"file" => file, "state" => state, "width" => width} = page <- pages do
      assert page["shown"] == [state], "#{file} at #{width} px shows only the state #{state}"
      assert page["text"] > 0, "#{file} at #{width} px shows the content of the state #{state}"
    end
  end

  defthen ~r/^the doc records the Owner's approval of each screen\z/, _, %{screens: screens} do
    for %{file: file, approved: approved} <- screens do
      assert approved =~ ~r/\AApproved \d{4}-\d{2}-\d{2}: ".+"\z/,
             "#{file} has the Owner's approval: #{approved}"
    end
  end

  # Scenario: Each part that repeats across the approved screens is a component with its states

  defgiven ~r/^the Owner approved the four screens\z/, _, _ do
    for %{approved: approved} <- DesignValues.screens().screens,
        do: assert(approved =~ ~r/\AApproved /)

    {:ok, %{components: DesignValues.components()}}
  end

  defwhen ~r/^the Owner opens the Phoenix Storybook of Conductor\z/, _, %{components: components} do
    assert components != [], "the README lists the components"

    for %{story: story} <- components do
      assert get(story_path(story)).status == 200, "the Storybook shows #{story}"
    end

    {:ok, %{}}
  end

  defthen ~r/^each part that repeats across the screens has one story page that holds all its states, at 1440 px and 390 px\z/,
          _,
          %{components: components} do
    # Each component that a page uses has its row, so no part goes without its story page and its baselines. The story
    # check (Conductor.StoryCheck, conductor#396) reads the pages for them; a component that no page uses needs none.
    stories = DesignValues.stories()

    for {module, name} = component <- StoryCheck.used() do
      assert Enum.any?(stories, &(&1.module == module and &1.story =~ "/#{name}.story.exs")),
             "#{StoryCheck.label(component)} has a story page"
    end

    for %{story: story, states: states} <- components, state <- states do
      assert File.read!(story) =~ ~s(id: :#{state}), "#{story} holds the state #{state}"
      assert get(iframe_path(story, state)).status == 200, "#{story} draws the state #{state}"
    end

    # Each story page has its baseline picture at 1440 px and 390 px, no wider than the window. The visual test
    # (test/conductor_web/storybook_visual_test.exs, tagged e2e) opens each page in a browser and compares it with them.
    for %{story: story} <- components, width <- @widths do
      name = story |> Path.basename(".story.exs") |> String.replace("_", "-")
      baseline = design("../baselines/story-#{name}-#{width}.png")
      assert File.exists?(baseline), "#{story} has its baseline at #{width} px"
      {picture_width, _height} = DesignValues.png_size(File.read!(baseline))
      assert picture_width in 1..width, "the baseline of #{story} at #{width} px fits the window"
    end
  end

  defthen ~r/^each story state looks as the part looks on the approved screens\z/, _, _ do
    screens = for %{file: file} <- DesignValues.screens().screens, do: File.read!(design(file))

    for %{story: story, states: states} <- DesignValues.components(), state <- states do
      case DesignValues.story_part(get(iframe_path(story, state)).resp_body) do
        # A line with no value or one value draws nothing, as on the screens with no count yet.
        nil ->
          assert state in ~w(empty one), "#{story}, state #{state} draws its part"

        part ->
          assert DesignValues.on_screens?(part, screens),
                 "#{story}, state #{state}: the #{inspect(part)} is drawn as on an approved screen"
      end
    end
  end

  # Scenario: The screens use one theme

  defgiven ~r/^the approved design\z/, _, _ do
    {:ok, %{screens: DesignValues.screens().screens, themes: DesignValues.themes()}}
  end

  defwhen ~r/^a test reads the stylesheets of the four screens\z/, _, %{screens: screens} do
    sheets =
      for %{file: file} <- screens, uniq: true do
        [_, href] = Regex.run(~r/<link rel="stylesheet" href="([^"]+)"/, File.read!(design(file)))
        href
      end

    # Each screen loads the built stylesheet; its source is designs.css, which imports the theme file.
    assert sheets == ["out/designs.css"]
    source = File.read!(design("designs.css"))
    assert source =~ ~s(@import "../../../#{DesignValues.theme_file()}")
    {:ok, %{source: source}}
  end

  defthen ~r/^each color, spacing, radius and type size comes from the one daisyUI theme of assets\/css\/app\.css\z/,
          _,
          %{screens: screens, themes: themes, source: source} do
    {tailwind, daisy} = Map.pop(themes, "@theme")
    assert Map.keys(daisy) |> Enum.sort() == ["dark", "light"]
    [dark, light] = [daisy["dark"], daisy["light"]]

    assert Map.keys(dark) == Map.keys(light),
           "the dark and the light theme define the same variables"

    for name <-
          ~w(--color-base-100 --color-base-content --color-primary --color-success --color-warning
                   --color-error --radius-box --radius-field --border) do
      assert Map.has_key?(dark, name), "the theme defines #{name}"
    end

    for name <- ~w(--font-sans --color-idle --color-line --color-muted),
        do:
          assert(
            Map.has_key?(tailwind, name) or Map.has_key?(dark, name),
            "the theme defines #{name}"
          )

    defined = Map.keys(dark) ++ Map.keys(tailwind)
    html = Enum.map_join(screens, &File.read!(design(&1.file)))

    for name <- DesignValues.vars_read(source <> html),
        String.starts_with?(name, ["--color-", "--radius-", "--text-", "--font-"]) do
      assert name in defined, "#{name} comes from the theme"
    end

    sheets = [design("designs.css") | for(%{file: file} <- screens, do: design(file))]
    assert DesignValues.literals(sheets) == []
  end

  # Scenario: No component rule repeats a literal value

  defgiven ~r/^the stylesheets and templates of Conductor\z/, _, _ do
    files = DesignValues.files()
    assert design("designs.css") in files
    assert "lib/conductor_web/components/core_components.ex" in files
    refute DesignValues.theme_file() in files
    {:ok, %{files: files}}
  end

  defwhen ~r/^the check runs\z/, _, %{files: files} do
    {:ok, %{literals: DesignValues.literals(files)}}
  end

  defthen ~r/^it finds no literal color or spacing value outside the theme file\z/, _, %{
    literals: literals
  } do
    assert literals == [], DesignValues.report(literals)
  end

  # Scenario: Each screen Card tests its page against its approved design

  defgiven ~r/^conductor#46, conductor#182 and conductor#203 wait on this Card\z/, _, _ do
    # The Owner moved the public board out of conductor#182 into a Card after the release (2026-12-07): its row names
    # no Card yet, so no Card's test names it.
    screens =
      for %{card: card} = screen <- DesignValues.screens().screens, card != nil, do: screen

    assert screens |> Enum.map(& &1.card) |> Enum.uniq() |> Enum.sort() == [46, 182, 203]
    {:ok, %{screens: screens}}
  end

  defwhen ~r/^this Card closes\z/, _, %{screens: screens} do
    {:ok,
     %{
       tests:
         Map.new(screens, &{&1.file, File.read!("test/features/conductor_#{&1.card}_test.exs")})
     }}
  end

  defthen ~r/^each of them names its approved screen, its story states and a visual test that snapshots both at 1440 px and 390 px\z/,
          _,
          %{tests: tests} do
    for {file, test} <- tests do
      assert test =~ "test/visual/designs/#{file}",
             "the Card's test names its approved screen #{file}"

      assert test =~ "storybook", "the Card's test names the story states of #{file}"

      assert test =~ ~r/visual test.*1440 px and 390 px/s,
             "the Card's test names its visual test of #{file}"
    end
  end

  defp design(file), do: Path.join(DesignValues.designs_dir(), file)

  # storybook/screen/lane.story.exs is at /storybook/screen/lane, and its state :working at the iframe of that path.
  defp story_path(story),
    do: "/storybook/" <> String.replace(story, ~r/^storybook\/|\.story\.exs\z/, "")

  defp iframe_path(story, state) do
    String.replace(story_path(story), "/storybook/", "/storybook/iframe/") <>
      "?variation_id=#{state}"
  end

  defp get(path) do
    ConnTest.dispatch(ConnTest.build_conn(), ConductorWeb.Endpoint, :get, path)
  end
end
