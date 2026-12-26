defmodule Conductor.Architecture.DepsFromCacheTest do
  @moduledoc """
  A CI job fetches deps only when its cache does not hold the deps of the exact `mix.lock` (conductor#428). Then a
  network fault at repo.hex.pm cannot fail a run whose `mix.lock` did not change, and a change of `mix.lock` changes the
  cache key, so CI fetches the new deps. In each job of `.gitea/workflows`:

  - each step that runs `mix deps.get`, `mix local.hex` or `mix local.rebar` has an `if:` with
    `steps.<id>.outputs.cache-hit != 'true'`;
  - the step `<id>` comes earlier in the job, uses `actions/cache`, holds `deps`, `~/.mix` and `~/.hex`, and has a key
    of `hashFiles` that names `mix.lock`;
  - a step that runs `mix deps.get` runs it up to 3 times, with a pause of 15 and 30 seconds, and runs no other mix
    task;
  - in a workflow on `pull_request`, each such step also has `steps.changes.outputs.code == 'true'` in its `if:`, so a
    pull request that changes only text fetches no deps (conductor#555).

  `mix test` runs this check, and the `lint-workflows` job of PR QA runs it with plain elixir, with no deps:
  `elixir -e ExUnit.start -r test/architecture/deps_from_cache_test.exs`. So it reads each workflow as lines, not with
  a YAML library: a line of two spaces and a name under `jobs:` starts a job, and a line of six spaces and a dash
  starts a step. This file holds no dollar sign: Gitea's fill changes each one in test/**.
  """
  use ExUnit.Case, async: true

  @retry "mix deps.get || { sleep 15; mix deps.get; } || { sleep 30; mix deps.get; }"

  test "each job fetches deps only on a miss of a cache keyed on mix.lock, with retries" do
    workflows = Path.wildcard(".gitea/workflows/*.{yml,yaml}")
    assert workflows != []

    faults = Enum.flat_map(workflows, &faults(&1, File.read!(&1)))
    assert faults == [], Enum.join(faults, "\n")
  end

  test "the check finds each fault, as the workflows had them before conductor#428" do
    workflow = """
    jobs:
      test:
        steps:
          - uses: actions/cache@v3
            with:
              path: |
                deps
                _build
              key: KEY
          - run: mix local.hex --force && mix local.rebar --force
          - run: mix deps.get
      laws:
        steps:
          - id: deps
            uses: actions/cache@v3
            with:
              path: |
                deps
                ~/.mix
                ~/.hex
              key: os-laws-LAWS
          # mix deps.get in a comment does not count.
          - if: steps.deps.outputs.cache-hit != 'true'
            run: nix develop --command bash -c "#{@retry} && mix test --only laws"
      good:
        steps:
          - id: deps
            uses: actions/cache@v3
            with:
              path: |
                deps
                ~/.mix
                ~/.hex
              key: os-mix-HASH
          - if: steps.changes.outputs.code == 'true' && steps.deps.outputs.cache-hit != 'true'
            run: mix local.hex --force && mix local.rebar --force
          - if: steps.deps.outputs.cache-hit != 'true'
            name: Fetch
            run: |
              #{@retry}
    """

    hash = "{{ hashFiles('mix.lock', 'flake.lock') }}"

    workflow =
      workflow
      |> String.replace("HASH", hash)
      |> String.replace("KEY", "os-" <> hash)
      |> String.replace("LAWS", "{{ hashFiles('flake.lock') }}")

    assert [
             "w.yml: the job test: the step at line 10 runs mix with no `if:` " <> skip,
             "w.yml: the job test: the step at line 11 runs mix with no `if:` " <> skip,
             "w.yml: the job test: the step at line 11 runs mix deps.get with no retry: " <>
               _retry,
             "w.yml: the job laws: the cache step deps at line 14 has no key of hashFiles that names mix.lock",
             "w.yml: the job laws: the step at line 23 runs mix deps.get and another mix task" <>
               _other
           ] = faults("w.yml", workflow)

    assert skip =~ "cache-hit"
  end

  test "the check finds a deps step of a pull request job that runs on a text-only push" do
    workflow = """
    on:
      pull_request:
        branches: [master]

    jobs:
      scan:
        steps:
          - id: deps
            uses: actions/cache@v3
            with:
              path: |
                deps
                ~/.mix
                ~/.hex
              key: os-mix-{{ hashFiles('mix.lock') }}
          - if: steps.deps.outputs.cache-hit != 'true'
            run: mix local.hex --force
          - if: steps.changes.outputs.code == 'true' && steps.deps.outputs.cache-hit != 'true'
            run: #{@retry}
    """

    assert [
             "w.yml: the job scan: the step at line 16 fetches deps on a text-only push" <> gate
           ] = faults("w.yml", workflow)

    assert gate =~ "steps.changes.outputs.code == 'true'"

    # The same steps in a workflow on push only: no text gate is needed.
    assert faults("w.yml", String.replace(workflow, "pull_request:", "push:")) == []
  end

  # Each fault of the workflow `text` at `path`, as a line that names the job and the line of the step.
  defp faults(path, text) do
    pull_request? = text =~ ~r/^  pull_request:/m

    for {job, steps} <- jobs(text),
        fault <- job_faults(steps, pull_request?),
        do: "#{path}: the job #{job}: #{fault}"
  end

  defp job_faults(steps, pull_request?) do
    Enum.flat_map(Enum.with_index(steps), fn {step, index} ->
      if mix_network?(step),
        do: text_faults(step, pull_request?) ++ step_faults(step, Enum.take(steps, index)),
        else: []
    end)
  end

  # A pull request that changes only text fetches no deps (conductor#555).
  defp text_faults(step, true) do
    if (field(step, "if") || "") =~ "steps.changes.outputs.code == 'true'",
      do: [],
      else: [
        "the step at line #{step.line} fetches deps on a text-only push: " <>
          "add `steps.changes.outputs.code == 'true'` to its `if:`"
      ]
  end

  defp text_faults(_step, false), do: []

  defp step_faults(step, earlier) do
    hits =
      for [id] <-
            Regex.scan(~r/steps\.([\w-]+)\.outputs\.cache-hit != 'true'/, field(step, "if") || "",
              capture: :all_but_first
            ),
          cache <- [Enum.find(earlier, &(field(&1, "id") == id))],
          not record_lookup?(cache),
          do: {id, cache}

    skip =
      case hits do
        [{id, cache} | _hits] ->
          cache_faults(step, id, cache)

        [] ->
          ["the step at line #{step.line} runs mix with no `if:` that skips it on a cache-hit"]
      end

    skip ++ fetch_faults(step)
  end

  defp cache_faults(step, id, nil),
    do: [
      "the step at line #{step.line} reads the cache-hit of #{id}, and no earlier step has the id #{id}"
    ]

  defp cache_faults(_step, id, cache) do
    held = for path <- ["deps", "~/.mix", "~/.hex"], path not in cache.lines, do: path

    [
      cache_step?(cache) || "the step #{id} at line #{cache.line} is not a step of actions/cache",
      held == [] ||
        "the cache step #{id} at line #{cache.line} does not hold #{Enum.join(held, ", ")}",
      keyed_on_mix_lock?(cache) ||
        "the cache step #{id} at line #{cache.line} has no key of hashFiles that names mix.lock"
    ]
    |> Enum.reject(&(&1 == true))
  end

  # The step that looks for a record of the same inputs (conductor#776). It holds no deps.
  defp record_lookup?(nil), do: false

  defp record_lookup?(step),
    do: String.starts_with?(field(step, "uses") || "", "actions/cache/restore@")

  defp cache_step?(step), do: String.starts_with?(field(step, "uses") || "", "actions/cache@")

  defp keyed_on_mix_lock?(step), do: (field(step, "key") || "") =~ ~r/hashFiles\([^)]*'mix\.lock'/

  defp fetch_faults(step) do
    run = Enum.join(step.lines, "\n")

    if run =~ "mix deps.get" do
      tasks =
        Regex.scan(~r/\bmix ([\w.]+)/, run, capture: :all_but_first)
        |> List.flatten()
        |> Enum.uniq()

      [
        String.contains?(run, @retry) ||
          "the step at line #{step.line} runs mix deps.get with no retry: run `#{@retry}`",
        tasks == ["deps.get"] ||
          "the step at line #{step.line} runs mix deps.get and another mix task: give each its own step"
      ]
      |> Enum.reject(&(&1 == true))
    else
      []
    end
  end

  defp mix_network?(step),
    do: Enum.any?(step.lines, &(&1 =~ ~r/\bmix (deps\.get|local\.hex|local\.rebar)\b/))

  # The value of the key `name` of a step, on its first line or on a line of its own.
  defp field(step, name) do
    Enum.find_value(step.lines, fn line ->
      case Regex.run(~r/^\s*(?:- )?#{name}:\s*(.*)\z/, line) do
        [_line, value] -> String.trim(value)
        nil -> nil
      end
    end)
  end

  # Each job of the workflow `text`, with its steps in order. A step is its first line number and its lines with no
  # comment line, each trimmed of its indent.
  defp jobs(text) do
    text
    |> String.split("\n")
    |> Enum.with_index(1)
    |> Enum.reduce({nil, []}, &line/2)
    |> elem(1)
    |> Enum.reverse()
    |> Enum.map(fn {job, steps} -> {job, steps |> Enum.reverse() |> Enum.map(&finish/1)} end)
  end

  defp finish(step), do: %{step | lines: Enum.reverse(step.lines)}

  # One line: `where` is nil outside `jobs:`, :jobs before its first job, or :job inside a job.
  defp line({line, n}, {where, jobs}) do
    cond do
      line =~ ~r/^jobs:\s*\z/ -> {:jobs, jobs}
      line =~ ~r/^\S/ or where == nil -> {nil, jobs}
      true -> {:job, job_line(line, n, jobs)}
    end
  end

  # A line inside `jobs:`: the start of a job, a comment, the start of a step, or a line of a step.
  defp job_line(line, n, jobs) do
    case Regex.run(~r/^  ([\w-]+):\s*\z/, line) do
      [_line, name] -> [{name, []} | jobs]
      nil -> step_line(String.trim(line), line =~ ~r/^      - /, n, jobs)
    end
  end

  defp step_line("#" <> _comment, _start?, _n, jobs), do: jobs
  defp step_line(text, true, n, jobs), do: add_step(jobs, %{line: n, lines: [text]})
  defp step_line(text, false, _n, jobs), do: add_line(jobs, text)

  defp add_step([{job, steps} | jobs], step), do: [{job, [step | steps]} | jobs]

  defp add_line([{job, [step | steps]} | jobs], line),
    do: [{job, [%{step | lines: [line | step.lines]} | steps]} | jobs]

  defp add_line(jobs, _line), do: jobs
end
