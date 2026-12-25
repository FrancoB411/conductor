defmodule Conductor.Architecture.MarkerPostsTest do
  @moduledoc """
  Only a Command posts a marker comment (conductor#209; guides/architecture/modules.md, sections 2 and 10). The
  failure names the file, the line and the module of each post outside the Commands.
  """

  use ExUnit.Case, async: true

  alias Conductor.MarkerPosts

  test "no module of lib/ but a Command posts a comment" do
    assert MarkerPosts.check() == :ok
  end

  test "a post through an alias, a capture or the full name fails, and a Command's post passes" do
    source = """
    defmodule Conductor.Inputs.Sensors.Board do
      alias Conductor.Adapters.GitHost, as: Host
      def a(card), do: Host.add_comment(card, "a")
      def b, do: &Conductor.Adapters.GitHost.add_comment/2
      def c(card), do: Host.add_marker(card, "c")
    end

    defmodule Conductor.Commands.ReportDelay do
      alias Conductor.Adapters.GitHost
      def run(card), do: GitHost.add_comment(card, "<!-- from=conductor -->")
    end
    """

    assert {:error, message} = MarkerPosts.check([{"lib/x.ex", source}])

    assert message =~
             "lib/x.ex:3: Conductor.Inputs.Sensors.Board calls Conductor.Adapters.GitHost.add_comment"

    assert message =~ "lib/x.ex:4: Conductor.Inputs.Sensors.Board"
    assert message =~ "lib/x.ex:5: Conductor.Inputs.Sensors.Board"
    refute message =~ "ReportDelay"
  end

  test "each allowed module still posts a comment, so no allowance outlives its post" do
    sources = MarkerPosts.lib_sources()

    for {module, _reason} <- MarkerPosts.allowed() do
      assert Enum.any?(sources, fn {_path, text} ->
               text =~ "defmodule #{module} do" and text =~ "add_comment"
             end),
             "#{module} posts no comment: delete it from the allowed modules of test/support/marker_posts.ex"
    end
  end
end
