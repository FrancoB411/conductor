defmodule Conductor.Architecture.OneMasterReadTest do
  @moduledoc """
  CI compares each pull request with the master commit that the run read at its start (conductor#368). So no job of
  `.gitea/workflows` reads master twice: a second read can find a newer master, and a compare with it failed five runs
  on 2026-12-08 with "no merge base". A job reads master once, in its step "Code changed?", and each later step uses
  the output base of that step. A read is a `git fetch` that names master.

  `mix test` runs this check, and the `lint-workflows` job of PR QA runs it with plain elixir, with no deps:
  `elixir -e ExUnit.start -r test/architecture/one_master_read_test.exs`. So it reads each workflow as lines, not
  with a YAML library: a line of two spaces and a name under `jobs:` starts a job.
  """
  use ExUnit.Case, async: true

  test "no job of a workflow reads master twice" do
    workflows = Path.wildcard(".gitea/workflows/*.{yml,yaml}")
    assert workflows != []

    for path <- workflows, {job, reads} <- reads(File.read!(path)) do
      assert length(reads) <= 1,
             "#{path}: the job #{job} reads master #{length(reads)} times, at lines " <>
               "#{Enum.join(reads, ", ")}. Read it once, in the step \"Code changed?\", and use its output base " <>
               "in each later step."
    end
  end

  # A tool that a step starts reads master too (conductor#385): on CI, Playwright reads the git info of its report with
  # a shallow fetch of master into the repo of the job. That cut the history, and diff-cover found no merge base.
  test "each Playwright config turns off its git info, which reads master on CI" do
    configs =
      "{test,assets}/**/playwright.config.{js,mjs,cjs,ts}"
      |> Path.wildcard()
      |> Enum.reject(&String.contains?(&1, "node_modules"))

    assert configs != []

    for path <- configs do
      assert File.read!(path) =~
               ~r/^\s*captureGitInfo:\s*\{\s*commit:\s*false,\s*diff:\s*false\s*\}/m,
             "#{path}: set `captureGitInfo: { commit: false, diff: false }`. On CI, Playwright reads its git info " <>
               "with a second read of master, a shallow fetch that cuts the history of the job's repo."
    end
  end

  test "the check finds a second read of master, as the diff-cover step made before conductor#368" do
    workflow = """
    name: PR QA
    jobs:
      test:
        steps:
          - name: Code changed?
            run: |
              git fetch -q origin master
          - run: |
              git fetch origin master
              diff-cover cover/cobertura.xml
      laws:
        steps:
          # git fetch origin master
          - run: git fetch -q origin master
      other:
        steps:
          - run: |
              git fetch origin refs/heads/master
              # git fetch origin master
    """

    assert reads(workflow) == %{"test" => [7, 9], "laws" => [14], "other" => [18]}
  end

  # Each job of the workflow `text`, with the number of each line of it that reads master. A comment does not count.
  defp reads(text) do
    text
    |> String.split("\n")
    |> Enum.with_index(1)
    |> Enum.reduce({nil, %{}}, &read/2)
    |> elem(1)
  end

  # One line: `where` is nil outside `jobs:`, :jobs before its first job, or the name of the job of the line.
  defp read({line, n}, {where, acc}) do
    case kind(line, where) do
      :jobs -> {:jobs, acc}
      :top -> {nil, acc}
      {:job, name} -> {name, acc}
      :read -> {where, Map.update(acc, where, [n], &(&1 ++ [n]))}
      :other -> {where, acc}
    end
  end

  defp kind(line, where) do
    cond do
      line =~ ~r/^jobs:\s*\z/ -> :jobs
      line =~ ~r/^\S/ -> :top
      true -> in_jobs(line, where)
    end
  end

  # A line inside `jobs:`: the start of a job, or a line of a job.
  defp in_jobs(_line, nil), do: :other

  defp in_jobs(line, where) do
    case Regex.run(~r/^  ([\w-]+):\s*\z/, line) do
      [_line, name] -> {:job, name}
      nil -> if is_binary(where) and read?(line), do: :read, else: :other
    end
  end

  defp read?(line),
    do:
      not String.starts_with?(String.trim_leading(line), "#") and
        line =~ ~r/\bgit\s+fetch\b.*\bmaster\b/
end
