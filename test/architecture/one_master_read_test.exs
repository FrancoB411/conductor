defmodule Conductor.Architecture.OneMasterReadTest do
  @moduledoc """
  CI compares each pull request with the master commit that the run read at its start (conductor#368). So no job of
  `.gitea/workflows` reads master twice: a second read can find a newer master, and a compare with it failed five runs
  on 2026-12-08 with "no merge base". A job reads master once, in its step "Code changed?", and each later step uses
  the output base of that step. A read is a `git fetch` that names master.
  """
  use ExUnit.Case, async: true

  test "no job of a workflow reads master twice" do
    workflows = Path.wildcard(".gitea/workflows/*.{yml,yaml}")
    assert workflows != []

    for path <- workflows,
        {job, reads} <- reads(YamlElixir.read_from_file!(path)) do
      assert length(reads) <= 1,
             "#{path}: the job #{job} reads master #{length(reads)} times: #{inspect(reads)}. Read it once, in the " <>
               "step \"Code changed?\", and use its output base in each later step."
    end
  end

  test "the check finds a second read of master, as the diff-cover step made before conductor#368" do
    workflow = %{
      "jobs" => %{
        "test" => %{
          "steps" => [
            %{"name" => "Code changed?", "run" => "git fetch -q origin master\nfiles=x"},
            %{"run" => "git fetch origin master\ndiff-cover cover/cobertura.xml"}
          ]
        },
        "laws" => %{
          "steps" => [
            %{"run" => "git fetch -q origin master"},
            %{"uses" => "actions/checkout@v4"}
          ]
        },
        "other" => %{
          "steps" => [%{"run" => "git fetch origin refs/heads/master\n# git fetch origin master"}]
        }
      }
    }

    assert %{"test" => [_first, _second], "laws" => [_one], "other" => [_ref]} = reads(workflow)
  end

  # Each job of `workflow`, with each line of its steps that reads master. A shell comment does not count.
  defp reads(workflow) do
    for {job, %{"steps" => steps}} <- workflow["jobs"], into: %{} do
      lines =
        for %{"run" => run} <- steps,
            line <- String.split(run, "\n"),
            not String.starts_with?(String.trim_leading(line), "#"),
            line =~ ~r/\bgit\s+fetch\b.*\bmaster\b/,
            do: String.trim(line)

      {job, lines}
    end
  end
end
