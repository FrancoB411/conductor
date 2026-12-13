defmodule Conductor.Architecture.RoadmapNamesNoGitHostTest do
  @moduledoc """
  Only the Gitea module of the GitHost Adapter names Gitea (conductor#73): the code of the roadmap graph reads the
  dependencies through GitHost callbacks that name no Git host, so a second Git host needs only a new module. The code
  of the Epic reads and closes a milestone the same way (conductor#425): the GitHost behaviour's types and callbacks
  name no Gitea term, and an Adapter calls no Core module.
  """

  use ExUnit.Case, async: true

  # The modules of the roadmap graph outside the Adapter: the Sensor, the Fact, the Event, the graph, the CommandPicker
  # and the Command; and the modules of the Epic that read and close a milestone (conductor#425).
  @roadmap_files [
    "lib/conductor/inputs/sensors/git_host.ex",
    "lib/conductor/core/facts/dependencies.ex",
    "lib/conductor/core/events/dependencies_changed.ex",
    "lib/conductor/core/roadmap.ex",
    "lib/conductor/core/command_picker.ex",
    "lib/conductor/commands/redraw_roadmap.ex",
    "lib/conductor/inputs/sensors/git_host/epic_reader.ex",
    "lib/conductor/commands/close_epic.ex"
  ]

  @behaviour_file "lib/conductor/adapters/git_host.ex"

  @gitea_module "lib/conductor/adapters/git_host/gitea.ex"

  test "the code of the roadmap graph names no Gitea" do
    for path <- @roadmap_files do
      refute File.read!(path) =~ ~r/gitea/i, "#{path} names Gitea"
    end
  end

  # The moduledoc names the module that config picks, so the check reads the code and the docs of each callback.
  test "the GitHost behaviour's types and callbacks name no Gitea term" do
    refute @behaviour_file |> File.read!() |> code_and_docs() =~ ~r/gitea/i,
           "#{@behaviour_file} names Gitea outside its moduledoc"
  end

  test "an Adapter calls no Core module" do
    for path <- Path.wildcard("lib/conductor/adapters/**/*.ex") do
      refute path |> File.read!() |> code() =~ "Core.", "#{path} calls a Core module"
    end
  end

  test "no module of lib/ but the Gitea module holds a Gitea API path or the Gitea URL" do
    for path <- Path.wildcard("lib/**/*.ex"), path != @gitea_module do
      refute File.read!(path) =~ ~r{/api/v1/|127\.0\.0\.1:3000}, "#{path} holds a Gitea URL"
    end
  end

  # The text of a module with its moduledoc left out.
  defp code_and_docs(text), do: String.replace(text, ~r/@moduledoc """.*?\n  """/s, "")

  # The text of a module with its docs, its typedocs and its comments left out.
  defp code(text),
    do:
      text
      |> String.replace(~r/@(moduledoc|doc|typedoc) ~?S?(""".*?"""|'''.*?'''|"[^"\n]*")/s, "")
      |> String.replace(~r/(^|\s)# [^\n]*/m, "")
end
