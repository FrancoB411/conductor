defmodule Conductor.Architecture.OneMasterReadTest do
  @moduledoc """
  CI compares each pull request with the master commit that the run read at its start (conductor#368). So no job of
  `.gitea/workflows` reads master twice: a second read can find a newer master, and a compare with it failed five runs
  on 2026-12-08 with "no merge base". A job reads master once, in its step "Code changed?", and each later step uses
  the output base of that step. A read is a `git fetch` that names master. The deps steps of a job (conductor#428)
  come after that read and read master no second time.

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

  # The deps steps of conductor#428 (the cache step `id: deps`, Hex, rebar and `mix deps.get` with its retry, and the
  # step of its own that `laws` now has) read no master: the one read of the job is in "Code changed?", before them.
  test "each job that fetches deps reads master at most once, and before its deps steps" do
    workflows = Path.wildcard(".gitea/workflows/*.{yml,yaml}")

    jobs =
      for path <- workflows,
          text = File.read!(path),
          reads = reads(text),
          {job, [first_fetch | _fetches]} <- fetches(text) do
        job_reads = Map.get(reads, job, [])

        assert length(job_reads) <= 1,
               "#{path}: the job #{job} reads master at lines #{Enum.join(job_reads, ", ")}. Read it once, in the " <>
                 "step \"Code changed?\"."

        assert Enum.all?(job_reads, &(&1 < first_fetch)),
               "#{path}: the job #{job} reads master at line #{Enum.join(job_reads, ", ")}, after its deps steps at " <>
                 "line #{first_fetch}. Read it in the step \"Code changed?\", before the deps steps."

        job
      end

    assert "laws" in jobs and "checks" in jobs and "e2e-part" in jobs
  end

  # Each run of a matrix (the two parts of the job e2e-part, conductor#438) runs the steps of its job, so it reads
  # master once too: the lines of `strategy:` belong to the job, and start no job of their own.
  test "the check reads a job with a matrix as one job" do
    workflow = """
    jobs:
      e2e:
        strategy:
          fail-fast: false
          matrix:
            part: [1, 2]
        steps:
          - name: Code changed?
            run: git fetch -q origin master
          - run: git fetch origin master
    """

    assert reads(workflow) == %{"e2e" => [9, 10]}
  end

  test "the check finds a read of master in the retry line of mix deps.get" do
    workflow = """
    jobs:
      laws:
        steps:
          - name: Code changed?
            run: git fetch -q origin master
          - id: deps
            uses: actions/cache@v3
          - name: mix deps.get
            run: mix deps.get || { sleep 15; git fetch origin master; mix deps.get; }
    """

    assert reads(workflow) == %{"laws" => [5, 9]}
    assert fetches(workflow) == %{"laws" => [8, 9]}
  end

  # Each job of the workflow `text`, with the number of each line of it that reads master. A comment does not count.
  defp reads(text), do: lines(text, &read?/1)

  # Each job of the workflow `text`, with the number of each line of it that runs `mix deps.get`.
  defp fetches(text), do: lines(text, &fetch?/1)

  defp lines(text, match?) do
    text
    |> String.split("\n")
    |> Enum.with_index(1)
    |> Enum.reduce({nil, %{}}, &line(&1, &2, match?))
    |> elem(1)
  end

  # One line: `where` is nil outside `jobs:`, :jobs before its first job, or the name of the job of the line.
  defp line({line, n}, {where, acc}, match?) do
    case kind(line, where, match?) do
      :jobs -> {:jobs, acc}
      :top -> {nil, acc}
      {:job, name} -> {name, acc}
      :match -> {where, Map.update(acc, where, [n], &(&1 ++ [n]))}
      :other -> {where, acc}
    end
  end

  defp kind(line, where, match?) do
    cond do
      line =~ ~r/^jobs:\s*\z/ -> :jobs
      line =~ ~r/^\S/ -> :top
      true -> in_jobs(line, where, match?)
    end
  end

  # A line inside `jobs:`: the start of a job, or a line of a job.
  defp in_jobs(_line, nil, _match?), do: :other

  defp in_jobs(line, where, match?) do
    case Regex.run(~r/^  ([\w-]+):\s*\z/, line) do
      [_line, name] -> {:job, name}
      nil -> if is_binary(where) and code?(line) and match?.(line), do: :match, else: :other
    end
  end

  defp code?(line), do: not String.starts_with?(String.trim_leading(line), "#")

  defp read?(line), do: line =~ ~r/\bgit\s+fetch\b.*\bmaster\b/

  defp fetch?(line), do: line =~ ~r/\bmix deps\.get\b/
end
