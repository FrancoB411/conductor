defmodule Conductor.Architecture.EachCiJobChecksSomethingTest do
  @moduledoc """
  Two rules of the jobs of `.gitea/workflows` (conductor#775):

  - "Every CI job checks something itself." A job that only repeats the results of other jobs, or only prints a line,
    waits for a free place of the runner and holds each Card. So each job checks out the repo, and has a step after it
    that does not read `needs.<job>.result`.
  - "No job of a pull request can be skipped as a whole." Conductor and Gitea both read a skipped job as passed. So a
    job of a workflow that runs on pull requests has no `if:` but the one that runs it after a failed job, and a job
    with `needs:` has that one. A job that has nothing to check skips its steps, not itself.

  `mix test` runs this check, and the `lint-workflows` job of PR QA runs it with plain elixir, with no deps:
  `elixir -e ExUnit.start -r test/architecture/each_ci_job_checks_something_test.exs`. So a skip of the job suite alone
  does not hide it. It reads each workflow as lines, not with a YAML library: a line of two spaces and a name under
  `jobs:` starts a job, and a line of four spaces and a name starts a key of the job. It fails a job that it cannot
  read, so a new form never passes unseen.
  """
  use ExUnit.Case, async: true

  # The one `if:` of a job of a pull request. <<36>> is the dollar sign, which Gitea's fill changes in test/**.
  @runs_after_a_failure <<36>> <> "{{ !cancelled() }}"

  test "every CI job checks something itself, and no job of a pull request can be skipped as a whole" do
    paths = Path.wildcard(".gitea/workflows/*.{yml,yaml}")
    assert ".gitea/workflows/pr-qa.yml" in paths

    assert Enum.map_join(paths, "\n", &(&1 |> faults(File.read!(&1)) |> Enum.join("\n")))
           |> String.trim() == ""
  end

  test "the check names a job that only reads the results of others, as the jobs e2e and test did" do
    text =
      workflow("""
        gate:
          if: #{@runs_after_a_failure}
          needs: [laws]
          steps:
            - name: Every part passed
              run: |
                [ "D{{ needs.laws.result }}" = success ] || exit 1
        gate-with-checkout:
          if: #{@runs_after_a_failure}
          needs: [laws]
          steps:
            - uses: actions/checkout@v4
            - run: '[ "D{{ contains(needs.*.result, 1) }}" = false ]'
            - env:
                RESULTS: D{{ toJSON(needs) }}
              run: exit 1
        no-op:
          steps:
            - run: echo "This job checks nothing."
      """)

    assert faults("w.yml", text) == [
             "w.yml: the job gate checks nothing itself" <> nothing(),
             "w.yml: the job gate-with-checkout checks nothing itself" <> nothing(),
             "w.yml: the job no-op checks nothing itself" <> nothing()
           ]
  end

  test "a job that reads a result and also checks the repo passes" do
    text =
      workflow("""
        report:
          if: #{@runs_after_a_failure}
          needs: [laws]
          steps:
            - run: echo "D{{ needs.laws.result }}"
            - uses: actions/checkout@v4
            - run: mix test
      """)

    assert faults("w.yml", text) == []
  end

  test "the check names each job of a pull request that can be skipped" do
    text =
      workflow("""
        other-if:
          if: gitea.event_name == 'push'
          steps:
            - uses: actions/checkout@v4
            - run: mix test
        always:
          if: always()
          needs: laws
          steps:
            - uses: actions/checkout@v4
            - run: mix test
        needs-alone:
          needs: laws
          # if: #{@runs_after_a_failure}
          steps:
            - uses: actions/checkout@v4
            - if: #{@runs_after_a_failure}
              run: mix test
      """)

    assert faults("w.yml", text) == [
             "w.yml: the job other-if can be skipped" <> skipped(),
             "w.yml: the job always can be skipped" <> skipped(),
             "w.yml: the job needs-alone can be skipped" <> skipped()
           ]

    # The same jobs in a workflow that runs on no pull request may be skipped.
    for on <- ["on:\n  push:\n    branches: [master]\n", "on: push\n"],
        do: assert(faults("w.yml", String.replace(text, "on:\n  pull_request:\n", on)) == [])

    # Each other form of the event counts too.
    for on <- ["on: [push, pull_request]\n", "on: pull_request\n", "\"on\":\n  - pull_request\n"],
        do:
          assert(
            length(faults("w.yml", String.replace(text, "on:\n  pull_request:\n", on))) == 3,
            on
          )
  end

  test "the check fails a job or a workflow that it cannot read" do
    assert faults("w.yml", "on: push\njobs: {a: {steps: []}}\n") == [
             "w.yml: the check reads no job"
           ]

    text =
      workflow("""
        short: {if: false, needs: laws}
        quoted:
          "if": false
          steps:
            - uses: actions/checkout@v4
            - run: mix test
      """)

    assert faults("w.yml", text) == [
             "w.yml: the check cannot read this line of a job: short: {if: false, needs: laws}",
             "w.yml: the check cannot read this line of a job: \"if\": false"
           ]
  end

  # A workflow on pull requests with one good job, laws, and the jobs `jobs`. D stands for the dollar sign.
  defp workflow(jobs) do
    """
    name: W
    on:
      pull_request:
    jobs:
      laws:
        steps:
          - uses: actions/checkout@v4
          - run: mix test
    """ <> String.replace(jobs, "D{{", <<36>> <> "{{")
  end

  defp nothing,
    do:
      ": it checks out no code, or it only reads the results of other jobs. Conductor reads each job by its own name, " <>
        "so remove this job."

  defp skipped,
    do:
      ": Conductor and Gitea read a skipped job as passed. Give it no `if:` but `if: #{@runs_after_a_failure}`, which " <>
        "a job with `needs:` must have, and skip its steps instead."

  # Each fault of the workflow `text` of the file `path`.
  defp faults(path, text) do
    lines = text |> String.split("\n") |> Enum.reject(&(&1 =~ ~r/^\s*(#|\z)/))
    {jobs, unread} = jobs(lines)
    pull_request? = on_pull_request?(lines)

    no_job = if jobs == [] and unread == [], do: ["the check reads no job"], else: []

    faults =
      no_job ++
        Enum.map(unread, &"the check cannot read this line of a job: #{String.trim(&1)}") ++
        Enum.flat_map(jobs, &job_faults(&1, pull_request?))

    Enum.map(faults, &"#{path}: #{&1}")
  end

  defp job_faults({name, lines}, pull_request?) do
    nothing =
      if checks?(lines), do: [], else: ["the job #{name} checks nothing itself#{nothing()}"]

    skipped =
      if pull_request? and skippable?(lines),
        do: ["the job #{name} can be skipped#{skipped()}"],
        else: []

    nothing ++ skipped
  end

  # A job checks something itself when it checks out the repo, and has another step that reads no result of a job.
  defp checks?(lines) do
    {checkouts, others} =
      lines |> steps() |> Enum.split_with(&(&1 =~ ~r/^\s*(- )?uses:\s*actions\/checkout@/m))

    checkouts != [] and Enum.any?(others, &(not reads_results?(&1)))
  end

  defp reads_results?(step), do: step =~ ~r/\bneeds\b[^}\n]*\bresult\b|\btoJSON\(\s*needs\b/i

  defp skippable?(lines) do
    case value(lines, "if") do
      nil -> value(lines, "needs") != nil
      condition -> condition != @runs_after_a_failure
    end
  end

  # The text after the key `key` of a job, on its own line; nil when the job has no such key.
  defp value(lines, key) do
    Enum.find_value(lines, fn line ->
      with [_line, text] <- Regex.run(~r/^    #{key}:(.*)\z/, line), do: String.trim(text)
    end)
  end

  # The text of each step of a job: a line of six spaces and a dash under `steps:` starts one.
  defp steps(lines) do
    lines
    |> Enum.drop_while(&(not (&1 =~ ~r/^    steps:\s*\z/)))
    |> Enum.drop(1)
    |> Enum.take_while(&(&1 =~ ~r/^     /))
    |> Enum.chunk_while([], &step/2, &{:cont, Enum.join(Enum.reverse(&1), "\n"), []})
    |> Enum.reject(&(&1 == ""))
  end

  defp step(line, step) do
    if line =~ ~r/^      - /,
      do: {:cont, Enum.join(Enum.reverse(step), "\n"), [line]},
      else: {:cont, [line | step]}
  end

  # Each job with its lines, in order, and each line under `jobs:` that has the place of a job or of a key of a job, and
  # not its form.
  defp jobs(lines) do
    {jobs, unread} =
      lines
      |> top_block(~r/^jobs:\s*\z/)
      |> Enum.reduce({[], []}, &job_line/2)

    {for({name, job} <- Enum.reverse(jobs), do: {name, Enum.reverse(job)}), Enum.reverse(unread)}
  end

  defp job_line(line, {jobs, unread}) do
    case {Regex.run(~r/^  ([\w-]+):\s*\z/, line), jobs} do
      {[_line, name], _jobs} -> {[{name, []} | jobs], unread}
      {nil, [{name, job} | rest]} -> in_job(line, {name, job}, rest, unread)
      {nil, []} -> {jobs, [line | unread]}
    end
  end

  defp in_job(line, {name, job}, rest, unread) do
    if line =~ ~r/^(     |    [\w-]+:)/,
      do: {[{name, [line | job]} | rest], unread},
      else: {[{name, job} | rest], [line | unread]}
  end

  # A workflow with no `on:` that the check can read counts as one on pull requests.
  defp on_pull_request?(lines) do
    key = ~r/^["']?on["']?:/

    case Enum.find(lines, &(&1 =~ key)) do
      nil -> true
      line -> Enum.any?([line | top_block(lines, key)], &(&1 =~ ~r/\bpull_request/))
    end
  end

  # The lines under the top line that matches `start`.
  defp top_block(lines, start) do
    lines
    |> Enum.drop_while(&(not (&1 =~ start)))
    |> Enum.drop(1)
    |> Enum.take_while(&(&1 =~ ~r/^[\s-]/))
  end
end
