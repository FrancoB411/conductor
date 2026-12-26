defmodule Conductor.Inputs.Sensors.CI do
  @moduledoc """
  Reads the CI jobs of every repo of the org (conductor#670), on its own Poller, through the GitHost Adapter. It sends
  one `CiJobs` Fact. It judges nothing: `Conductor.Core.CiCatalog` calculates the times and the budgets.

  One read takes the runs that the StateKeeper needs: first each run that it holds and that was not over, then the
  newest runs that it does not hold, of the last 7 days. After a restart the StateKeeper holds none, so each read also
  goes on with older runs until it holds the 7 days.

  **Bound:** one read reads the jobs of at most 40 runs, and sends at most 200 jobs. The Poller stops it after 5 seconds.

  Gitea names neither the workflow of a job nor the jobs that it needs. So the read also gets the file of each workflow
  of these runs, from the default branch of its repo. A run whose file is not there has the name of the file, and the
  needed jobs of its jobs are `:unknown`.

  A read that fails sends no Fact, and `read/0` gives the error.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.CiCatalog
  alias Conductor.Core.Facts.CiJobs
  alias Conductor.Runtime.StateKeeper

  require Logger

  # The next read takes the runs that go past these.
  @most_runs 40
  @most_jobs 200

  @doc "Reads the runs that the StateKeeper needs once, and sends them to it as one Fact."
  @spec read() :: :ok | {:error, term()}
  def read do
    held = StateKeeper.ci_held()

    with {:ok, listed} <- GitHost.ci_runs(held.counts),
         {:ok, runs} <- listed |> needed(held) |> GitHost.read_each(&with_jobs/1),
         runs = CiCatalog.first(runs, @most_jobs),
         {:ok, workflows} <- workflows(runs) do
      StateKeeper.update(%CiJobs{ci_runs: Enum.map(runs, &named(&1, workflows))})
    else
      {:error, why} ->
        Logger.error("The CI Sensor could not read: #{inspect(why)}")
        {:error, why}
    end
  end

  # The runs to read: those that go on, then the newest ones that the StateKeeper does not hold. A run that is over runs
  # again when a person starts it again, and then it goes on.
  defp needed(listed, held) do
    new =
      listed
      |> Enum.reject(
        &(&1.created_at < held.since or (&1.over? and {&1.repo, &1.id} in held.over))
      )
      |> Enum.sort_by(& &1.created_at, :desc)

    # The runner takes the oldest job first, so the oldest runs that go on tell whether it runs anything.
    (Enum.sort_by(held.open, & &1.created_at) ++ new)
    |> Enum.uniq_by(&{&1.repo, &1.id})
    |> Enum.take(@most_runs)
  end

  defp with_jobs(run) do
    with {:ok, jobs} <- GitHost.ci_jobs(run),
         do: {:ok, Map.merge(run, %{jobs: jobs, over?: Enum.all?(jobs, &(&1.status == :done))})}
  end

  # The workflow of each file that the runs name: its name and the jobs that each of its jobs needs.
  defp workflows(runs) do
    files = runs |> Enum.map(&Map.take(&1, [:repo, :branch, :file])) |> Enum.uniq()

    with {:ok, workflows} <- GitHost.read_each(files, &GitHost.ci_workflow/1),
         do: {:ok, files |> Enum.zip(workflows) |> Map.new()}
  end

  defp named(run, workflows) do
    %{name: name, needs: needs} = workflows[Map.take(run, [:repo, :branch, :file])]

    Map.merge(run, %{
      workflow: name,
      jobs: Enum.map(run.jobs, &Map.put(&1, :needs, needs_of(needs, &1.name)))
    })
  end

  # A job with a matrix runs as `<name> (<values>)`.
  defp needs_of(needs, name),
    do: needs[name] || needs[name |> String.split(" (") |> hd()] || :unknown
end
