defmodule Conductor.Architecture.NightlyRunsEveryTestTest do
  @moduledoc """
  The nightly run runs every test (conductor#776). A job of PR QA skips its work when it finds a record of the same
  inputs. So each step of `.gitea/workflows/pr-qa.yml` that looks for a record has `gitea.event_name != 'schedule'` in its
  `if:`, and no job but the four skippable ones looks for one. The nightly run then finds a wrong skip within a day.
  """
  use ExUnit.Case, async: true

  @workflow ".gitea/workflows/pr-qa.yml"
  @restore "actions/cache/restore"

  test "no step looks for a record in the nightly run, and only the four skippable jobs look for one" do
    lookups =
      for {job, %{"steps" => steps}} <- YamlElixir.read_from_file!(@workflow)["jobs"],
          step <- steps,
          String.starts_with?(step["uses"] || "", @restore),
          do: {job, step}

    assert lookups |> Enum.map(&elem(&1, 0)) |> Enum.sort() == ~w(e2e-1 e2e-2 law-mutants laws)

    for {job, step} <- lookups do
      terms = step["if"] |> String.split("&&") |> Enum.map(&String.trim/1)

      assert "gitea.event_name != 'schedule'" in terms,
             "#{@workflow}: the job #{job} looks for a record in the nightly run"
    end
  end
end
