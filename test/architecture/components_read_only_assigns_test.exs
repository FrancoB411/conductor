defmodule Conductor.Architecture.ComponentsReadOnlyAssignsTest do
  @moduledoc """
  A component reads only the assigns it is given; no component calls a GitHost (conductor#453). The page reads the
  facts through its queries and passes them in, so a story draws a component with no Conductor behind it, and a
  component never waits on a Git host.

  The check walks each module of `lib/conductor_web/components/` with the walk of the Credo checks
  (`Conductor.Check.Calls`, aliases resolved) and fails on each call of a module of Conductor outside `ConductorWeb`,
  such as `Conductor.Adapters.GitHost` or a query of `Conductor.Inputs`, and on each read of the app's config.
  """

  use ExUnit.Case, async: true

  # The walk of credo/checks/ is not part of the app: test/test_helper.exs loads it before the first test.
  @compile {:no_warn_undefined, Conductor.Check.Calls}

  alias Conductor.Check.Calls

  @components "lib/conductor_web/components/**/*.ex"

  test "no component of lib/conductor_web/components reads anything but its assigns" do
    sources = for path <- Enum.sort(Path.wildcard(@components)), do: {path, File.read!(path)}
    assert Enum.any?(sources, fn {path, _} -> path =~ "lane_components.ex" end)
    assert breaks(sources) == [], message(breaks(sources))
  end

  test "a call of the GitHost, through an alias or a capture, a query and a config read each fail" do
    source = """
    defmodule ConductorWeb.Parts do
      use Phoenix.Component
      alias Conductor.Adapters.GitHost, as: Host
      alias Conductor.Inputs.API.Queries

      def a(assigns), do: assign(assigns, :issue, Host.get_issue(assigns.card))
      def b, do: &Conductor.Adapters.GitHost.list_issues/1
      def c(assigns), do: assign(assigns, :cards, Queries.Progress.read())
      def d, do: Application.get_env(:conductor, :github_url)
    end
    """

    assert [
             "x.ex:6: ConductorWeb.Parts calls Conductor.Adapters.GitHost.get_issue",
             "x.ex:7: ConductorWeb.Parts calls Conductor.Adapters.GitHost.list_issues",
             "x.ex:8: ConductorWeb.Parts calls Conductor.Inputs.API.Queries.Progress.read",
             "x.ex:9: ConductorWeb.Parts calls Application.get_env"
           ] = breaks([{"x.ex", source}])
  end

  test "a call of ConductorWeb, Phoenix, Gettext or Elixir passes" do
    source = """
    defmodule ConductorWeb.Parts do
      use Phoenix.Component
      alias ConductorWeb.MilestoneLayout
      alias Phoenix.LiveView.JS

      def a(assigns), do: assign(assigns, :layout, MilestoneLayout.layout(assigns.order, assigns.edges, 1, & &1))
      def b(id), do: JS.set_attribute({"data-top", ""}, to: "#" <> id)
      def c(cards), do: Enum.map(cards, &String.upcase(&1.title))
    end
    """

    assert breaks([{"x.ex", source}]) == []
  end

  defp breaks(sources) do
    for {path, text} <- sources, found <- Calls.breaks(path, text, &reads_outside?/1), do: found
  end

  defp reads_outside?(%{call: call}) do
    (String.starts_with?(call, "Conductor.") and not String.starts_with?(call, "ConductorWeb.")) or
      String.starts_with?(call, "Application.")
  end

  defp message(breaks) do
    "A component reads only the assigns it is given (conductor#453): the page reads the facts and passes them in.\n" <>
      Enum.join(breaks, "\n")
  end
end
