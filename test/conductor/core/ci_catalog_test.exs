defmodule Conductor.Core.CiCatalogTest do
  # conductor#670: the catalog of the CI jobs, their budgets and the signals of CI.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Adapters.GitHost.Gitea.Workflows
  alias Conductor.Core.Capacity
  alias Conductor.Core.CiCatalog

  @now 1_798_227_000
  @hour 3600
  @day 24 * @hour

  defp run(id, at, jobs, repo \\ "app"),
    do: %{
      repo: repo,
      id: id,
      workflow: "PR QA",
      created_at: at,
      over?: Enum.all?(jobs, &(&1.status == :done)),
      jobs: jobs
    }

  defp job(name, from, to, more \\ []),
    do:
      Map.merge(
        %{
          name: name,
          needs: [],
          status: :done,
          conclusion: "success",
          started_at: from,
          ended_at: to,
          again?: false
        },
        Map.new(more)
      )

  # `count` runs, one each `every` seconds up to now, each with the job `name` that takes `took` seconds.
  defp runs(name, count, took, every \\ 600),
    do: for(n <- 1..count//1, at = @now - n * every, do: run(n, at, [job(name, at, at + took)]))

  defp signal(runs, id, now \\ @now),
    do: runs |> CiCatalog.signals(now) |> Enum.find(&(&1.id == id))

  defp value(signal), do: signal |> Capacity.newest() |> elem(1)

  defp queued(at, more \\ []),
    do:
      job("laws", nil, nil, [status: :queued, conclusion: nil] ++ more)
      |> then(&run(99, at, [&1]))

  # The enforced rule of the Card: "Every CI job has a budget".
  describe "Every CI job has a budget" do
    test "each job with 20 runs has one: its fixed one, or 1.25 times its 90th percentile" do
      fixed = Application.fetch_env!(:conductor, CiCatalog)[:jobs]
      names = Enum.map(fixed, fn {"PR QA / " <> name, _minutes} -> name end)
      catalog = CiCatalog.catalog(Enum.flat_map(["lint" | names], &runs(&1, 20, 120)), @now)

      assert map_size(catalog) == map_size(fixed) + 1
      for {title, minutes} <- fixed, do: assert(catalog["app " <> title].budget == minutes)
      assert %{kind: :ci_learned, budget: 2.5} = catalog["app PR QA / lint"]
    end

    test "each fixed budget names a job that CI runs, so a new name of a job leaves no dead budget" do
      path = ".gitea/workflows/pr-qa.yml"
      %{name: workflow, needs: needs} = Workflows.needs(path, File.read!(path))
      jobs = for {name, _needs} <- needs, do: "#{workflow} / #{name}"

      for {title, minutes} <- Application.fetch_env!(:conductor, CiCatalog)[:jobs] do
        assert title in jobs
        assert minutes > 0
      end
    end

    test "Boundaries: a job has no learned budget, and no signal, before its 20th run" do
      assert %{budget: nil, runs: 19} =
               CiCatalog.catalog(runs("lint", 19, 120), @now)["app PR QA / lint"]

      assert signal(runs("lint", 19, 120), "CI job app PR QA / lint") == nil
      assert %{limit: 2.5} = signal(runs("lint", 20, 120), "CI job app PR QA / lint")
    end

    test "the same job name in two repos has two entries" do
      other = for run <- runs("lint", 20, 600), do: %{run | repo: "site"}
      catalog = CiCatalog.catalog(runs("lint", 20, 120) ++ other, @now)
      assert catalog["app PR QA / lint"].budget == 2.5
      assert catalog["site PR QA / lint"].budget == 12.5
    end
  end

  test "a job whose run time does not change gives no warning in 7 days of reads" do
    # One run each 30 minutes for 14 days. Conductor starts 7 days ago, and reads every 10 minutes.
    all = runs("lint", 14 * 48, 300, 1800)

    Enum.reduce((7 * 144)..0//-1, nil, fn read, before ->
      now = @now - read * 600
      held = all |> Enum.filter(&(&1.created_at + 300 <= now)) |> CiCatalog.keep(now)
      state = held |> signal("CI job app PR QA / lint", now) |> Capacity.state(before)
      assert state == :ok
      state
    end)
  end

  test "a job is judged from 10 runs of the last 24 hours on" do
    old = for run <- runs("laws", 30, 600), do: shift(run, -@day)
    assert signal(old ++ runs("laws", 9, 60), "CI job app PR QA / laws") == nil

    assert value(signal(old ++ runs("laws", 10, 60), "CI job app PR QA / laws")) == 1.0
  end

  defp shift(run, by) do
    jobs =
      for job <- run.jobs,
          do: %{job | started_at: job.started_at + by, ended_at: job.ended_at + by}

    %{run | id: run.id + 1000, created_at: run.created_at + by, jobs: jobs}
  end

  test "a cancelled, a skipped or a running job has no run time" do
    at = @now - 600

    jobs = [
      job("a", at, at + 9, conclusion: "cancelled"),
      job("b", nil, at, conclusion: "skipped"),
      job("c", at, nil, status: :running, conclusion: nil),
      job("d", at, at + 60, conclusion: "failure")
    ]

    assert Map.keys(CiCatalog.catalog([run(1, at, jobs)], @now)) == ["app PR QA / d"]
  end

  describe "the queue wait" do
    test "runs from the end of the last needed job, also of a job with a matrix" do
      at = @now - 1000

      jobs = [
        job("image", at, at + 60),
        job("part (1)", at, at + 90),
        job("part (2)", at, at + 120),
        job("laws", at + 150, at + 200, needs: ["image", "part"])
      ]

      assert CiCatalog.catalog([run(1, at, jobs)], @now)["app PR QA / laws"].queue_wait == 0.5
    end

    test "is not known for a job that ran again, or whose needed jobs are not known" do
      at = @now - 1000

      for more <- [[again?: true], [needs: :unknown], [needs: ["gone"]]] do
        jobs = [job("laws", at + 500, at + 600, more)]
        assert CiCatalog.catalog([run(1, at, jobs)], @now)["app PR QA / laws"].queue_wait == nil
      end
    end

    test "Boundaries: the queue has a signal from 10 jobs of the last hour on" do
      assert signal(runs("lint", 9, 10, 60), "CI queue wait") == nil
      assert value(signal(runs("lint", 10, 10, 60), "CI queue wait")) == 0.0
      assert signal(runs("lint", 20, 10, @hour), "CI queue wait") == nil
    end
  end

  describe "the runner that runs nothing" do
    test "Zero: no run, no waiting job, or a running job gives 0" do
      running = run(1, @now - 9000, [job("suite", @now - 8000, nil, status: :running)])
      blocked = queued(@now - 9000, status: :blocked)

      for runs <- [[], [blocked], [running, queued(@now - 9000)]],
          do: assert(value(signal(runs, "CI runner")) == 0.0)
    end

    test "One: the time runs from the end of the last job, so a busy runner between two jobs gives no warning" do
      ended = run(1, @now - 9000, [job("suite", @now - 8000, @now - 60)])
      assert value(signal([queued(@now - 9000)], "CI runner")) == 150.0
      assert value(signal([ended, queued(@now - 9000)], "CI runner")) == 1.0
    end

    test "a job that a push cancelled in the queue does not hide a runner that runs nothing" do
      cancelled = run(1, @now - 900, [job("laws", nil, @now - 60, conclusion: "cancelled")])
      assert value(signal([cancelled, queued(@now - 1800)], "CI runner")) == 30.0
    end

    test "a job that runs again gives no wait, as nobody knows since when it waits" do
      assert value(signal([queued(@now - 9000, again?: true)], "CI runner")) == 0.0
    end
  end

  describe "keep/2" do
    test "Boundaries: a run of 7 days goes, the newest read of a run counts, and the newest run comes first" do
      old = run(1, @now - 7 * @day - 1, [])
      edge = run(2, @now - 7 * @day, [])
      before = queued(@now - 60)
      again = %{before | over?: true}

      assert CiCatalog.keep([again, old, edge, before], @now) == [again, edge]
    end

    test "Many: it keeps the newest 5,000 jobs" do
      jobs = for n <- 1..10, do: job("j#{n}", @now - 60, @now)
      kept = CiCatalog.keep(for(n <- 1..600, do: run(n, @now - n, jobs)), @now)
      assert length(kept) == 500
      assert hd(kept).id == 1
    end
  end

  property "each 90th percentile and each queue wait are those of the job records" do
    check all(
            records <-
              list_of({integer(0..900), integer(1..900), integer(0..900)},
                min_length: 20,
                max_length: 60
              )
          ) do
      # The needed job takes `need` seconds, then the job waits `wait` and takes `took`.
      runs =
        for {{need, took, wait}, n} <- Enum.with_index(records, 1) do
          at = @now - 3000 - n
          ready = at + need

          jobs = [
            job("image", at, ready),
            job("x", ready + wait, ready + wait + took, needs: ["image"])
          ]

          run(n, at, jobs)
        end

      entry = CiCatalog.catalog(runs, @now)["app PR QA / x"]
      for_jobs = fn index -> Enum.map(records, &elem(&1, index)) end

      assert rank?(for_jobs.(1), entry.run_time * 60)
      assert rank?(for_jobs.(2), entry.queue_wait * 60)
      assert_in_delta entry.budget, entry.run_time * 1.25, 1.0e-9
      assert value(signal(runs, "CI job app PR QA / x")) == entry.run_time
    end
  end

  # Whether `p90` is a value of `values` that at least 90% of them do not pass, and the next lower value is not.
  defp rank?(values, p90) do
    p90 = round(p90)
    share = fn limit -> Enum.count(values, &(&1 <= limit)) / length(values) end
    p90 in values and share.(p90) >= 0.9 and share.(p90 - 1) < 0.9
  end

  # conductor#732: the two charts of CI.
  describe "hours/2" do
    # A run of two days ago, so that the runs cover each of the 24 hours.
    defp old, do: run(1, @now - 2 * @day, [])

    test "Zero: no run gives no value, and an hour with no job has no place in use" do
      assert CiCatalog.hours([], @now) == List.duplicate(%{in_use: nil, wait: nil}, 24)
      assert CiCatalog.hours([old()], @now) == List.duplicate(%{in_use: 0.0, wait: nil}, 24)
    end

    test "One: a job counts in each hour for the part of it that it ran, also when it still runs" do
      ended = job("a", @now - 5400, @now - 1800)
      runs = job("b", @now - 900, nil, status: :running, conclusion: nil)
      waits = job("c", nil, nil, status: :queued, conclusion: nil)
      hours = CiCatalog.hours([old(), run(2, @now - 6000, [ended, runs, waits])], @now)

      assert [%{in_use: 0.0}, %{in_use: 0.5}, %{in_use: 0.75}] = Enum.take(hours, -3)
    end

    test "Many: a cancelled job held its place too, and the wait is the 90th percentile of the starts of the hour" do
      jobs =
        for n <- 1..10,
            from = @now - 3000 + n * 60,
            do: job("job-#{n}", from, from + 360, conclusion: "cancelled")

      assert %{in_use: 1.0, wait: 10.0} =
               [old(), run(2, @now - 3060, jobs)] |> CiCatalog.hours(@now) |> List.last()
    end

    test "Boundaries: an hour that starts before the oldest run is unknown, not empty" do
      run = run(1, @now - 2 * @hour, [job("a", @now - 2 * @hour, @now)])
      hours = CiCatalog.hours([run], @now)
      assert Enum.take(hours, -3) |> Enum.map(& &1.in_use) == [nil, 1.0, 1.0]

      assert [%{in_use: nil}, %{in_use: nil}] =
               [%{run | created_at: @now - @hour + 1}] |> CiCatalog.hours(@now) |> Enum.take(-2)
    end

    property "the places in use of the 24 hours add up to the time that the jobs ran" do
      check all(
              jobs <-
                list_of({integer(1..(@day - 1)), integer(0..7200)}, max_length: 30)
            ) do
        jobs = for {back, took} <- jobs, do: job("a", @now - back, min(@now - back + took, @now))
        hours = CiCatalog.hours([old(), run(2, @now - @day, jobs)], @now)

        assert_in_delta Enum.sum_by(hours, & &1.in_use) * @hour,
                        Enum.sum_by(jobs, &(&1.ended_at - &1.started_at)),
                        0.01
      end
    end
  end
end
