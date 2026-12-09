defmodule Conductor.PrQa do
  @moduledoc """
  The real steps of the job test of `.gitea/workflows/pr-qa.yml`, for the scenarios that run them on a repo in a
  temporary folder (conductor#368, conductor#385): the run text of a step, the step "Code changed?" and the diff-cover
  line of the step "Changed lines are covered". The runner of CI runs each step with `sh -e`.
  """

  import ExUnit.Assertions

  @workflow ".gitea/workflows/pr-qa.yml"

  @doc "The run text of the step `name` of the job test."
  def step!(name) do
    steps = @workflow |> YamlElixir.read_from_file!() |> get_in(["jobs", "test", "steps"])
    step = Enum.find(steps, &(&1["name"] == name))
    assert step, "#{@workflow}: the job test has no step #{inspect(name)}"
    step["run"]
  end

  @doc """
  Runs the step "Code changed?" in the clone `ci`, and returns its outputs as a map. It writes the output file in
  `tmp`, and asserts that the step passes.
  """
  def code_changed!(ci, tmp) do
    output = Path.join(tmp, "github_output")

    {out, code} =
      System.cmd("sh", ["-e", "-c", step!("Code changed?")],
        cd: ci,
        env: [{"GITHUB_OUTPUT", output}],
        stderr_to_stdout: true
      )

    assert code == 0, out

    for line <- output |> File.read!() |> String.split("\n", trim: true), into: %{} do
      [key, value] = String.split(line, "=", parts: 2)
      {key, value}
    end
  end

  @doc """
  Runs the diff-cover line of the step "Changed lines are covered" in the clone `ci`, with `base` as the step output
  base, on a cobertura report that gives `hits` to line 2 of change.py and 1 to its line 1. Returns `{output, code}`.
  """
  def diff_cover(ci, base, hits) do
    File.mkdir_p!(Path.join(ci, "cover"))
    File.write!(Path.join(ci, "cover/cobertura.xml"), cobertura(ci, hits))

    line =
      "Changed lines are covered"
      |> step!()
      |> String.split("\n")
      |> Enum.find(&String.starts_with?(&1, "diff-cover "))

    assert line, "the step \"Changed lines are covered\" has no diff-cover line"
    command = String.replace(line, ~r/.\{\{ steps\.changes\.outputs\.base \}\}/, base)
    System.cmd("sh", ["-e", "-c", command], cd: ci, stderr_to_stdout: true)
  end

  defp cobertura(source, hits) do
    """
    <?xml version="1.0" ?>
    <coverage line-rate="1" branch-rate="0" version="1" timestamp="1">
    <sources><source>#{source}</source></sources>
    <packages><package name="p" line-rate="1" branch-rate="0" complexity="0"><classes>
    <class name="change.py" filename="change.py" line-rate="1" branch-rate="0" complexity="0"><methods/><lines>
    <line number="1" hits="1"/><line number="2" hits="#{hits}"/>
    </lines></class></classes></package></packages>
    </coverage>
    """
  end
end
