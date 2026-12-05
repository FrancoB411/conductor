defmodule Conductor.Features.Conductor248Test do
  # dendral/conductor#248: the four release screens share one approved design. The screens are whole-page mockups in
  # test/visual/designs/ (its README lists each screen, its data states, its Card and the Owner's approval); the one
  # theme is the daisyUI theme pair of assets/css/app.css; Conductor.DesignValues (test/support/design_values.ex)
  # reads both. Scenarios 1, 2 and 5 are tagged @pending in the feature file until the Owner approves the screens in
  # the side doc: nothing is made into a component before that (the Card, Implementation Plan, step 2).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-248.feature"

  alias Conductor.DesignValues

  @screens ~w(landing.html progress.html board.html controls.html)
  @data_states ~w(empty one short long error)
  @widths [1440, 390]

  # Scenario: The Owner approves the whole screens first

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

  defwhen ~r/^the Owner opens the design side doc\z/, _, %{doc: doc} do
    assert doc =~ ~r{\Ahttps://claude\.ai/(code/)?artifact/[\w-]+\z},
           "the README names the side doc"

    {:ok, %{shots: File.read!(design("../shoot.mjs"))}}
  end

  defthen ~r/^it shows the landing page, the Progress page, the public board and the Controls page as whole pages at 1440 px and 390 px\z/,
          _,
          %{screens: screens, shots: shots} do
    for width <- @widths, do: assert(shots =~ "#{width}", "the shots are taken at #{width} px")
    # The shots take every screen and state of the README's table: the script reads the table.
    assert shots =~ "README.md", "the shots take each screen of the README"
    assert length(screens) == 4
  end

  defthen ~r/^each page shows its data states: no data, one item, short, long, and error where it applies\z/,
          _,
          %{screens: screens} do
    for %{file: file, states: states} <- screens do
      assert DesignValues.states(File.read!(design(file))) == states,
             "#{file} shows the states its row names"

      if file in ~w(progress.html board.html) do
        assert @data_states -- states == [],
               "#{file} shows no data, one item, short, long and error"
      end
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

    {:ok, %{components: components()}}
  end

  defwhen ~r/^the Owner opens the Phoenix Storybook of Conductor\z/, _, %{components: components} do
    assert components != [], "the README lists the components"
    {:ok, %{}}
  end

  defthen ~r/^each part that repeats across the screens has one story page that holds all its states, at 1440 px and 390 px\z/,
          _,
          %{components: components} do
    for %{module: module, story: story, states: states} <- components do
      assert Code.ensure_loaded?(module), "#{inspect(module)} is a function component"
      text = File.read!(story)

      for state <- states,
          do: assert(text =~ ~s(id: :#{state}), "#{story} holds the state #{state}")
    end
  end

  defthen ~r/^each story state looks as the part looks on the approved screens\z/, _, _ do
    shots = File.read!(design("../shoot.mjs"))

    assert shots =~ "storybook",
           "the shots take each story state, so the Owner compares them with the screens"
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
    assert literals == [],
           "literal values outside #{DesignValues.theme_file()}:\n" <>
             Enum.map_join(literals, "\n", fn {file, line, value} ->
               "#{file}:#{line}: #{value}"
             end)
  end

  # Scenario: Each screen Card tests its page against its approved design

  defgiven ~r/^conductor#46, conductor#182 and conductor#203 wait on this Card\z/, _, _ do
    screens = DesignValues.screens().screens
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

  # The rows of the table "Components" of the README: component, module, story file, states.
  defp components do
    text = File.read!(design("README.md"))

    case String.split(text, "## Components", parts: 2) do
      [_, section] ->
        for line <- String.split(section, "\n"),
            [_, module, story, states] <- [
              Regex.run(~r/^\| [^|]+ \| `([\w.]+)` \| `([^`]+)` \| ([^|]+) \|/, line)
            ] do
          %{
            module: Module.concat([module]),
            story: story,
            states: states |> String.split(",") |> Enum.map(&String.trim/1)
          }
        end

      [_] ->
        []
    end
  end
end
