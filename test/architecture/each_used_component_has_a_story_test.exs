defmodule Conductor.Architecture.EachUsedComponentHasAStoryTest do
  # The story check (conductor#396, Conductor.StoryCheck): each public function component that a page of
  # lib/conductor_web uses has a story under storybook/. `mix precommit` runs it with the other tests. The other tests
  # run the check on small apps of their own, to show which calls count.
  use ExUnit.Case, async: true

  alias Conductor.StoryCheck

  @moduletag :tmp_dir

  test "each component that a page of lib/conductor_web uses has a story" do
    assert StoryCheck.check() == :ok
  end

  test "a call counts from a page and from a component that a page uses, through a private one",
       %{tmp_dir: tmp} do
    lib =
      app(tmp, %{
        "parts.ex" => """
        defmodule Demo.Parts do
          use Phoenix.Component

          def outer(assigns), do: ~H"<div><.inner /></div>"
          def inner(assigns), do: ~H"<p>inner</p>"
          def deep(assigns), do: ~H"<p>deep</p>"
          def unused(assigns), do: ~H"<div><.lonely /></div>"
          def lonely(assigns), do: ~H"<p>lonely</p>"
        end
        """,
        "page_live.ex" => """
        defmodule Demo.PageLive do
          use Phoenix.LiveView
          import Demo.Parts

          def render(assigns), do: ~H"<main><.outer /><.block /><.link href='/'>x</.link></main>"
          defp block(assigns), do: ~H"<section><.deep /></section>"
        end
        """
      })

    assert StoryCheck.used(lib) ==
             MapSet.new([{Demo.Parts, :outer}, {Demo.Parts, :inner}, {Demo.Parts, :deep}])
  end

  test "a call in a doc example, a HEEx comment or a story does not count", %{tmp_dir: tmp} do
    lib =
      app(tmp, %{
        "parts.ex" => """
        defmodule Demo.Parts do
          use Phoenix.Component

          @doc \"\"\"
          An example:

              <.in_doc />
          \"\"\"
          def shown(assigns), do: ~H"<p>shown</p>"
          def in_doc(assigns), do: ~H"<p>doc</p>"
          def in_comment(assigns), do: ~H"<p>comment</p>"
        end
        """,
        "page_live.ex" => """
        defmodule Demo.PageLive do
          use Phoenix.LiveView
          import Demo.Parts

          def render(assigns) do
            ~H\"\"\"
            <%!-- <.in_comment /> --%>
            <.shown />
            \"\"\"
          end
        end
        """
      })

    stories = Path.join(tmp, "storybook")
    File.mkdir_p!(stories)

    File.write!(Path.join(stories, "shown.story.exs"), """
    defmodule Storybook.Shown do
      use PhoenixStorybook.Story, :component
      def function, do: &Demo.Parts.shown/1
      def template, do: ~s(<.in_story />)
    end
    """)

    assert StoryCheck.used(lib) == MapSet.new([{Demo.Parts, :shown}])
    assert StoryCheck.check(lib, stories) == :ok
  end

  test "an embedded template is a page, and a call through an alias counts", %{tmp_dir: tmp} do
    lib =
      app(tmp, %{
        "parts.ex" => """
        defmodule Demo.Web.Parts do
          use Phoenix.Component

          def frame(assigns), do: ~H"<div>frame</div>"
        end
        """,
        "page_html.ex" => """
        defmodule Demo.PageHTML do
          use Phoenix.Component
          alias Demo.Web.Parts

          embed_templates "page_html/*"
        end
        """,
        "page_html/home.html.heex" => "<Parts.frame />"
      })

    assert StoryCheck.check(lib, Path.join(tmp, "none")) == {:error, ["Demo.Web.Parts.frame/1"]}
  end

  defp app(tmp, files) do
    lib = Path.join(tmp, "lib")

    for {file, text} <- files do
      path = Path.join(lib, file)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, text)
    end

    lib
  end
end
