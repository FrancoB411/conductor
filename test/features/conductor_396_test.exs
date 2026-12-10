defmodule Conductor.Features.Conductor396Test do
  # dendral/conductor#396: each function component that a page uses has a story in the Storybook, and the story check
  # (Conductor.StoryCheck) fails on a used component with no story and names it. Scenario 2 runs the check on a small
  # app of its own in a temporary folder. Scenario 3 opens each story page of the start page's big cards and the
  # landing page's parts through the real Endpoint, as the Storybook serves them in dev.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-396.feature"

  alias Conductor.StoryCheck
  alias ConductorWeb.LandingComponents
  alias ConductorWeb.ScreenComponents
  alias Phoenix.ConnTest

  @moduletag :tmp_dir

  # The big cards of the start page, and the repeated parts of the landing page.
  @blocks [
    {ScreenComponents, :big_card},
    {LandingComponents, :section},
    {LandingComponents, :lead},
    {LandingComponents, :feature},
    {LandingComponents, :step},
    {LandingComponents, :adapter},
    {LandingComponents, :new_tab}
  ]

  # Scenario: Each used component has a story

  defgiven ~r/^the function components that the templates of lib\/conductor_web call\z/, _, _ do
    used = StoryCheck.used()
    assert {ScreenComponents, :wing_mark} in used, "the check reads the calls of the templates"
    {:ok, %{lib: "lib/conductor_web", stories: "storybook"}}
  end

  defwhen ~r/^the story check runs\z/, _, %{lib: lib, stories: stories} do
    {:ok, %{result: StoryCheck.check(lib, stories)}}
  end

  defthen ~r/^each of them has a story under storybook\/\z/, _, %{result: result} do
    assert result == :ok, "used components with no story: #{inspect(result)}"
  end

  # Scenario: A new component with no story

  defgiven ~r/^a page that calls a function component with no story\z/, _, %{tmp_dir: tmp} do
    lib = Path.join(tmp, "lib")
    stories = Path.join(tmp, "storybook")
    File.mkdir_p!(lib)
    File.mkdir_p!(stories)

    File.write!(Path.join(lib, "parts.ex"), """
    defmodule Demo.Parts do
      use Phoenix.Component

      def told(assigns), do: ~H"<p>told</p>"
      def untold(assigns), do: ~H"<p>untold</p>"
    end
    """)

    File.write!(Path.join(lib, "page_live.ex"), """
    defmodule Demo.PageLive do
      use Phoenix.LiveView
      import Demo.Parts

      def render(assigns), do: ~H"<main><.told /><.untold /></main>"
    end
    """)

    File.write!(Path.join(stories, "told.story.exs"), """
    defmodule Storybook.Told do
      use PhoenixStorybook.Story, :component
      def function, do: &Demo.Parts.told/1
    end
    """)

    {:ok, %{lib: lib, stories: stories}}
  end

  defthen ~r/^it fails and names that component\z/, _, %{result: result} do
    assert result == {:error, ["Demo.Parts.untold/1"]}
  end

  # Scenario: The repeated page blocks

  defgiven ~r/^the big cards of the start page and the sections of the landing page\z/, _, _ do
    {:ok, %{used: StoryCheck.used(), storied: StoryCheck.storied()}}
  end

  defwhen ~r/^the reader opens the Storybook\z/, _, _ do
    pages =
      for {_module, name} <- @blocks,
          into: %{},
          do: {name, get("/storybook/screen/#{name}").status}

    {:ok, %{pages: pages}}
  end

  defthen ~r/^each block is a function component with its own story, and the pages call it\z/,
          _,
          %{used: used, storied: storied, pages: pages} do
    for {module, name} = block <- @blocks do
      label = StoryCheck.label(block)
      assert function_exported?(module, name, 1), "#{label} is a public function component"
      assert block in used, "a page calls #{label}"
      assert block in storied, "#{label} has a story"
      assert pages[name] == 200, "the Storybook shows the story of #{label}"
    end
  end

  defp get(path), do: ConnTest.dispatch(ConnTest.build_conn(), ConductorWeb.Endpoint, :get, path)
end
