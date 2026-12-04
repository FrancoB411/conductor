defmodule Conductor.Architecture.RoadmapNamesNoGitHostTest do
  @moduledoc """
  Only the Gitea module of the GitHost Adapter names Gitea (conductor#73): the code of the roadmap graph reads the
  dependencies through GitHost callbacks that name no Git host, so a second Git host needs only a new module.
  """

  use ExUnit.Case, async: true

  # The modules of the roadmap graph outside the Adapter: the Sensor, the Fact, the Event, the graph, the CommandPicker
  # and the Command.
  @roadmap_files [
    "lib/conductor/inputs/sensors/git_host.ex",
    "lib/conductor/core/facts/dependencies.ex",
    "lib/conductor/core/events/dependencies_changed.ex",
    "lib/conductor/core/roadmap.ex",
    "lib/conductor/core/command_picker.ex",
    "lib/conductor/commands/redraw_roadmap.ex"
  ]

  @gitea_module "lib/conductor/adapters/git_host/gitea.ex"

  test "the code of the roadmap graph names no Gitea" do
    for path <- @roadmap_files do
      refute File.read!(path) =~ ~r/gitea/i, "#{path} names Gitea"
    end
  end

  test "no module of lib/ but the Gitea module holds a Gitea API path or the Gitea URL" do
    for path <- Path.wildcard("lib/**/*.ex"), path != @gitea_module do
      refute File.read!(path) =~ ~r{/api/v1/|127\.0\.0\.1:3000}, "#{path} holds a Gitea URL"
    end
  end
end
