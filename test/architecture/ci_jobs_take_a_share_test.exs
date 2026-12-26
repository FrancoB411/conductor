defmodule Conductor.Architecture.CiJobsTakeAShareTest do
  @moduledoc """
  Each CI job takes a fixed share of the workstation (conductor#456; guides/architecture/capacity.md, "The Engineers
  and CI Share the Cores"). Each job of each workflow runs its BEAMs with ERL_FLAGS `+S n:n +SDcpu n:n` and the
  busy-wait of each kind of scheduler off, from the env of its workflow or its own, and the jobs that the runner runs
  at once fit the threads of the workstation. A BEAM with no `+S` starts one scheduler for each thread, 14 in each job,
  and an idle scheduler spins before it sleeps.
  """
  use ExUnit.Case, async: true

  # The CI runner runs 4 jobs at once: the CI places of the Progress page (conductor#732), so Conductor holds the count
  # once. WSL gives the workstation 14 threads (.wslconfig, processors=14).
  @runner_jobs Application.compile_env!(:conductor, [Conductor.Core.CapacityCharts, :ci_places])
  @threads 14

  test "each job of each workflow runs its BEAMs with a fixed share of schedulers that fits the machine" do
    workflows = Path.wildcard(".gitea/workflows/*.{yml,yaml}")
    assert workflows != []

    for path <- workflows,
        workflow = YamlElixir.read_from_file!(path),
        {name, job} <- workflow["jobs"] do
      flags = Map.merge(workflow["env"] || %{}, job["env"] || %{})["ERL_FLAGS"]

      assert share(flags) != nil,
             "#{path}, job #{name}: its env sets no ERL_FLAGS with \"+S n:n +SDcpu n:n\" and \"+sbwt none " <>
               "+sbwtdcpu none +sbwtdio none\", so each BEAM starts one scheduler for each thread, and spins. " <>
               "Set it in the workflow's env."

      assert share(flags) * @runner_jobs <= @threads,
             "#{path}, job #{name}: #{@runner_jobs} jobs of #{share(flags)} schedulers pass the #{@threads} threads"
    end
  end

  test "the share takes the same count of schedulers and dirty CPU schedulers, with no busy-wait" do
    off = " +sbwt none +sbwtdcpu none +sbwtdio none"
    assert share("+S 3:3 +SDcpu 3:3" <> off) == 3
    assert share("+S 3:3 +SDcpu 3:3") == nil
    assert share("+S 3:3 +SDcpu 3:3 +sbwt none +sbwtdcpu none") == nil
    assert share("+S 3:3" <> off) == nil
    assert share("+S 3:3 +SDcpu 14:14" <> off) == nil
    assert share(nil) == nil
  end

  # The schedulers of `flags`, when they set the same count for the schedulers and the dirty CPU schedulers, and turn
  # off the busy-wait of each kind of scheduler.
  defp share(flags) when is_binary(flags) do
    with [s] <- Regex.run(~r/\+S (\d+):\1\b/, flags, capture: :all_but_first),
         [^s] <- Regex.run(~r/\+SDcpu (\d+):\1\b/, flags, capture: :all_but_first),
         true <- Enum.all?(~w(sbwt sbwtdcpu sbwtdio), &(flags =~ ~r/\+#{&1} none\b/)),
         do: String.to_integer(s),
         else: (_none -> nil)
  end

  defp share(_none), do: nil
end
