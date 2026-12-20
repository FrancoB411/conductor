defmodule Conductor.PrQa do
  @moduledoc """
  The real steps of the jobs of `.gitea/workflows/pr-qa.yml`, for the scenarios that run them (conductor#368,
  conductor#385, conductor#415, conductor#416, conductor#438): the run text of a step, the step "Code changed?", the
  step of the gate job test, and the changed-line gate that the step "Changed lines are covered" of the job suite and
  `mix precommit` run. The runner of CI runs each step with `sh -e`.
  """

  import ExUnit.Assertions

  @workflow ".gitea/workflows/pr-qa.yml"

  # The changed-line gate that the CI step "Changed lines are covered" and `mix precommit` run (conductor#415).
  @gate "scripts/changed-lines-covered.exs"
  @gate_path Path.expand("../../#{@gate}", __DIR__)

  @doc "The steps of the job `job`, in order."
  def steps!(job) do
    steps = @workflow |> YamlElixir.read_from_file!() |> get_in(["jobs", job, "steps"])
    assert steps, "#{@workflow}: no job #{job}"
    steps
  end

  @doc "The run text of the step `name` of the job `job`."
  def step!(job, name) do
    step = job |> steps!() |> Enum.find(&(&1["name"] == name))
    assert step, "#{@workflow}: the job #{job} has no step #{inspect(name)}"
    step["run"]
  end

  @doc "Runs the step text `script` as the runner of CI does, with `sh -e`. Returns `{output, code}`."
  def sh(script, opts \\ []),
    do: System.cmd("sh", ["-e", "-c", script], [stderr_to_stdout: true] ++ opts)

  @doc """
  Runs the run text `run` of the step of the gate job test as the runner does, with each job it needs at success
  unless `results` names it, as `%{"e2e" => "failure"}` (conductor#416, conductor#438). Returns `{output, code}`.
  """
  def gate(run, results) do
    script =
      Regex.replace(~r/.\{\{ needs\.([\w-]+)\.result \}\}/, run, fn _match, part ->
        Map.get(results, part, "success")
      end)

    sh(script)
  end

  @doc """
  Runs the step "Code changed?" of the job `job` in the clone `ci`, and returns its outputs as a map. It writes the
  output file in `tmp`, and asserts that the step passes.
  """
  def code_changed!(ci, tmp, job \\ "suite"), do: outputs!(step!(job, "Code changed?"), ci, tmp)

  @doc """
  Runs the step text `script` in the clone `ci`, and returns its outputs as a map. It writes the output file in `tmp`,
  and asserts that the step passes. The step "Code changed?" of Code Scan runs here too (conductor#555). `env` holds
  the `env:` of the step, as `[{"EVENT", "schedule"}]`.
  """
  def outputs!(script, ci, tmp, env \\ []) do
    output = Path.join(tmp, "github_output")

    {out, code} =
      System.cmd("sh", ["-e", "-c", script],
        cd: ci,
        env: [{"GITHUB_OUTPUT", output} | env],
        stderr_to_stdout: true
      )

    assert code == 0, out
    read_outputs(output)
  end

  @doc "The outputs that a step wrote in the file `output`, as the runner's GITHUB_OUTPUT, as a map."
  def read_outputs(output) do
    for line <- output |> File.read!() |> String.split("\n", trim: true), into: %{} do
      [key, value] = String.split(line, "=", parts: 2)
      {key, value}
    end
  end

  @doc """
  The changed-line gate line of the CI step "Changed lines are covered", with `base` in place of the step output base.
  """
  def ci_gate(base) do
    line =
      "suite"
      |> step!("Changed lines are covered")
      |> String.split("\n")
      |> Enum.find(&String.starts_with?(&1, "elixir #{@gate} "))

    assert line, "the step \"Changed lines are covered\" does not run #{@gate}"
    String.replace(line, ~r/.\{\{ steps\.changes\.outputs\.base \}\}/, base)
  end

  @doc "The changed-line gate line of `mix precommit` (conductor#415), as `mix cmd` runs it."
  def precommit_gate do
    precommit = Mix.Project.config()[:aliases][:precommit]
    entry = Enum.find(precommit, &String.starts_with?(&1, "cmd elixir #{@gate} "))
    assert entry, "mix precommit does not run #{@gate}"
    String.replace_prefix(entry, "cmd ", "")
  end

  @doc """
  Runs the gate line `command` with `sh -e`, with the script of this repo, so it runs in a folder outside it too.
  `opts` go to `System.cmd/3`. Returns `{output, code}`.
  """
  def run_gate(command, opts), do: sh(String.replace(command, @gate, @gate_path), opts)

  @doc """
  Runs the gate line `command` in the clone `dir`, on a cobertura report of `file` that gives `hits[n]` to its line
  `n`. Returns `{output, code}`.
  """
  def run_gate(dir, command, file, hits) do
    File.mkdir_p!(Path.join(dir, "cover"))
    File.write!(Path.join(dir, "cover/cobertura.xml"), cobertura(dir, file, hits))
    run_gate(command, cd: dir)
  end

  @doc """
  Runs the gate line of the step "Changed lines are covered" in the clone `ci`, with `base` as the step output base,
  on a cobertura report that gives `hits` to line 2 of change.py and 1 to its line 1. Returns `{output, code}`.
  """
  def diff_cover(ci, base, hits),
    do: run_gate(ci, ci_gate(base), "change.py", %{1 => 1, 2 => hits})

  defp cobertura(source, file, hits) do
    lines =
      for {n, count} <- Enum.sort(hits), into: "", do: ~s(<line number="#{n}" hits="#{count}"/>)

    """
    <?xml version="1.0" ?>
    <coverage line-rate="1" branch-rate="0" version="1" timestamp="1">
    <sources><source>#{source}</source></sources>
    <packages><package name="p" line-rate="1" branch-rate="0" complexity="0"><classes>
    <class name="#{file}" filename="#{file}" line-rate="1" branch-rate="0" complexity="0"><methods/><lines>
    #{lines}
    </lines></class></classes></package></packages>
    </coverage>
    """
  end
end
