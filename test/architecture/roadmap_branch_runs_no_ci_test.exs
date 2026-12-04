defmodule Conductor.Architecture.RoadmapBranchRunsNoCITest do
  @moduledoc """
  A redraw of the roadmap graph writes on its own branch (conductor#161). No CI workflow runs on a push to that branch,
  so a redraw costs no CI run: no workflow of `.gitea/workflows` names a push among its triggers.
  """
  use ExUnit.Case, async: true

  test "no CI workflow runs on a push" do
    workflows = Path.wildcard(".gitea/workflows/*.{yml,yaml}")
    assert workflows != []

    for path <- workflows do
      triggers = path |> YamlElixir.read_from_file!() |> Map.fetch!("on") |> Map.keys()
      refute "push" in triggers, "#{path} runs on a push: #{inspect(triggers)}"
    end
  end
end
