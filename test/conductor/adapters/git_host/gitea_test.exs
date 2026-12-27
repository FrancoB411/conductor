defmodule Conductor.Adapters.GitHost.GiteaTest do
  # dendral/conductor#17: the Gitea module reads recorded real Gitea answers (test/cassettes/gitea_*.json) correctly.
  # Contract level: CI replays each cassette with no network (Conductor.Adapters.GitHost.Gitea.Cassette). The page
  # tests, which change the page size in the app's config, are in gitea_pages_test.exs.
  use ExUnit.Case, async: true

  import Conductor.Adapters.GitHost.Gitea.Cassette,
    only: [with_gitea_stub: 2, requests: 1, read: 1, check!: 2]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.Gitea.Twin.Route
  alias Conductor.Core.CodeReview.Diff
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Plug.Conn
  alias Req.Test

  # A CI file that the folder lists (conductor#122).
  @gone %{"type" => "file", "name" => "qa.yml", "path" => ".gitea/workflows/qa.yml"}

  @recorded_comment "The Engineer of conductor#84 wrote this comment to record the Gitea Adapter's comment call " <>
                      "(test/cassettes/gitea_add_comment.json). No approved input of this Card changed."

  # dendral/conductor#581: the merged pull requests that Gitea updated since a time, each with its Card, Gitea's time of
  # the merge and its merge commit. Recorded on Sat 2026-12-19 since 16:00 UTC: the search of the org's closed pull
  # requests gives five, in Gitea's order. Each body's first line is `Closes #<n>`. The read of pull request 583 came
  # later the same day through the Gitea MCP tool, because this session had no Gitea token to record it. It holds the
  # fields that the Adapter and the Gitea twin's contract read. Its `merge_base` is the first parent of its merge
  # commit, as in the four recorded reads. conductor#537 added the statuses of each head and the search of the org's
  # Cards. They came on Sun 2026-12-20 through the Gitea MCP tool, for the same reason. The search holds only the five
  # merged Cards, none with a label; Gitea also gave other Cards updated since 16:00.
  test "merged_since gives each merged pull request updated since the time, with its Card and merge commit" do
    with_gitea_stub("gitea_merges", fn ->
      assert {:ok, merges} = Gitea.merged_since("2026-12-19T16:00:00Z")

      assert Enum.sort_by(merges, & &1.merged_at) ==
               [
                 %{
                   card: "conductor#589",
                   merged_at: "2026-12-19T16:01:27Z",
                   merge_commit: "ba354a2bcd2bd446465a6bfbb2056157c1587d89",
                   green_at: DateTime.to_unix(~U[2026-12-19 16:00:07Z]),
                   labels: []
                 },
                 %{
                   card: "conductor#505",
                   merged_at: "2026-12-19T16:22:34Z",
                   merge_commit: "29dd0ed8f578f18612720c328b92312e9d493a98",
                   green_at: DateTime.to_unix(~U[2026-12-19 16:21:32Z]),
                   labels: []
                 },
                 %{
                   card: "conductor#531",
                   merged_at: "2026-12-19T16:37:53Z",
                   merge_commit: "bfbfc726b905ae51c2265a93febb51a731c3df02",
                   green_at: DateTime.to_unix(~U[2026-12-19 16:36:10Z]),
                   labels: []
                 },
                 %{
                   card: "conductor#595",
                   merged_at: "2026-12-19T16:53:47Z",
                   merge_commit: "20cdba54d540092a7c790e7c8926c864332f65f0",
                   green_at: DateTime.to_unix(~U[2026-12-19 16:52:49Z]),
                   labels: []
                 },
                 # Merged after 17:00: the Measures Sensor leaves it out of the 16:00 to 17:00 period.
                 %{
                   card: "conductor#529",
                   merged_at: "2026-12-19T17:06:42Z",
                   merge_commit: "270fc6d4d023245404c4d0e13356e84096e79bbf",
                   green_at: DateTime.to_unix(~U[2026-12-19 17:05:31Z]),
                   labels: []
                 }
               ]
    end)
  end

  # dendral/conductor#581: the forms of a body's first line, and the pull requests that count in no measure. A stub
  # stands in for Gitea, since no recorded period holds each form.
  test "merged_since reads the Card of each body form, and leaves out a pull request with no Card or no merge" do
    pull = fn repo, number, merged_at, body ->
      %{
        "number" => number,
        "repository" => %{"full_name" => repo},
        "pull_request" => %{"merged" => merged_at != nil, "merged_at" => merged_at},
        "body" => body
      }
    end

    pulls = [
      pull.("dendral/conductor", 1, "2026-12-19T16:10:00Z", "Closes dendral/harness#7\nmore"),
      pull.("dendral/conductor", 2, "2026-12-19T16:20:00Z", "closes other-org/tool#8"),
      # No Card on the first line, no merge, a word other than Closes, a repo of another org, and no body.
      pull.("dendral/conductor", 3, "2026-12-19T16:30:00Z", "Fixes the build\nCloses #9"),
      pull.("dendral/conductor", 4, nil, "Closes #10"),
      pull.("dendral/conductor", 5, "2026-12-19T15:59:59Z", "Closes: #11"),
      pull.("other-org/conductor", 6, "2026-12-19T16:40:00Z", "Closes #12"),
      pull.("dendral/conductor", 7, "2026-12-19T16:50:00Z", nil),
      # A repo path of three names and an issue with no number name no Card.
      pull.("dendral/conductor", 8, "2026-12-19T16:55:00Z", "Closes a/b/c#13"),
      pull.("dendral/conductor", 9, "2026-12-19T16:56:00Z", "Closes #x")
    ]

    # conductor#537: the head of pull request 1 turned green at 16:05, and the search of the org's Cards gives the
    # labels of its Card; the head of pull request 2 has no CI status.
    job = fn state, at ->
      %{
        "context" => "PR QA / test (pull_request)",
        "status" => state,
        "description" => "",
        "target_url" => "/dendral/conductor/actions/runs/1/jobs/1",
        "updated_at" => at
      }
    end

    Test.stub(Gitea, fn conn ->
      conn = Conn.fetch_query_params(conn)

      case {conn.request_path, conn.query_params["type"]} do
        {"/api/v1/repos/issues/search", "issues"} ->
          Test.json(conn, [
            %{
              "number" => 7,
              "repository" => %{"full_name" => "dendral/harness"},
              "labels" => [%{"name" => "change/irreversible"}, %{"name" => "Building"}]
            }
          ])

        {"/api/v1/repos/issues/search", _pulls} ->
          Test.json(conn, pulls)

        {"/api/v1/repos/dendral/conductor/pulls/1", _} ->
          Test.json(conn, %{
            "merged" => true,
            "merge_commit_sha" => "c1",
            "head" => %{"sha" => "h1"}
          })

        {"/api/v1/repos/dendral/conductor/pulls/2", _} ->
          Test.json(conn, %{"merged" => true, "head" => %{"sha" => "h2"}})

        {"/api/v1/repos/dendral/conductor/commits/h1/status", _} ->
          Test.json(conn, %{
            "statuses" => [
              job.("success", "2026-12-19T16:01:00Z"),
              %{
                job.("success", "2026-12-19T16:05:00Z")
                | "context" => "PR QA / e2e (pull_request)"
              }
            ]
          })

        {"/api/v1/repos/dendral/conductor/commits/h2/status", _} ->
          Test.json(conn, %{"statuses" => []})
      end
    end)

    assert Route.cassette(fn ->
             Gitea.merged_since("2026-12-19T16:00:00Z")
           end) ==
             {:ok,
              [
                %{
                  card: "harness#7",
                  merged_at: "2026-12-19T16:10:00Z",
                  merge_commit: "c1",
                  green_at: DateTime.to_unix(~U[2026-12-19 16:05:00Z]),
                  labels: ["change/irreversible", "Building"]
                },
                %{
                  card: "other-org/tool#8",
                  merged_at: "2026-12-19T16:20:00Z",
                  merge_commit: nil,
                  green_at: nil,
                  # A Card of another org is in no search of the org's Cards.
                  labels: nil
                }
              ]}

    # A failed read of a pull request fails the read.
    Test.stub(Gitea, fn conn ->
      case conn.request_path do
        "/api/v1/repos/issues/search" -> Test.json(conn, Enum.take(pulls, 1))
        _pull -> conn |> Conn.put_status(500) |> Test.json(%{"message" => "down"})
      end
    end)

    assert {:error, _why} =
             Route.cassette(fn ->
               Gitea.merged_since("2026-12-19T16:00:00Z")
             end)
  end

  # dendral/conductor#722: a stub that waits stands in for a slow Gitea, and counts its open calls.
  describe "merged_since with 150 merges" do
    # Gitea holds 150 merges on 3 pages. The read of pull request `failed` answers 500. Some answers take longer, so
    # the reads end in another order than they start.
    defp slow_gitea(failed \\ nil) do
      calls = :counters.new(1, [])
      test = self()

      Test.stub(Gitea, fn conn ->
        :counters.add(calls, 1, 1)
        send(test, {:open_calls, :counters.get(calls, 1)})
        conn = Conn.fetch_query_params(conn)
        path = String.split(conn.request_path, "/")
        Process.sleep(if String.ends_with?(conn.request_path, ["0", "5"]), do: 10, else: 2)
        :counters.sub(calls, 1, 1)

        if "pulls" in path and List.last(path) == "#{failed}",
          do: conn |> Conn.put_status(500) |> Test.json(%{"message" => "down"}),
          else: Test.json(conn, slow_answer(conn.query_params, path))
      end)
    end

    defp slow_answer(%{"type" => "issues"}, _path), do: []

    defp slow_answer(%{"type" => "pulls", "page" => page, "limit" => limit}, _path) do
      [page, limit] = Enum.map([page, limit], &String.to_integer/1)

      for n <- Enum.slice(1..150, (page - 1) * limit, limit) do
        %{
          "number" => n,
          "repository" => %{"full_name" => "dendral/conductor"},
          "pull_request" => %{"merged" => true, "merged_at" => "2026-12-19T16:10:00Z"},
          "body" => "Closes ##{n}"
        }
      end
    end

    defp slow_answer(_params, path) do
      if "pulls" in path,
        do: %{
          "merged" => true,
          "merge_commit_sha" => "c" <> List.last(path),
          "head" => %{"sha" => "h"}
        },
        else: %{"statuses" => []}
    end

    defp slow_merges, do: Route.cassette(fn -> Gitea.merged_since("2026-12-19T16:00:00Z") end)

    # The most calls that were open at the same time.
    defp most_open(most \\ 0) do
      receive do
        {:open_calls, open} -> most_open(max(most, open))
      after
        0 -> most
      end
    end

    test "Many: it gives the merges in the order of the search, with at most 8 open calls" do
      :ok = slow_gitea()
      assert {:ok, merges} = slow_merges()

      assert Enum.map(merges, &{&1.card, &1.merge_commit}) ==
               for(n <- 1..150, do: {"conductor##{n}", "c#{n}"})

      assert most_open() in 2..8
    end

    test "Exceptions: one failed read of a merge gives its error, and no part of the list" do
      :ok = slow_gitea(75)
      assert {:error, "Gitea answered 500" <> _} = slow_merges()
    end
  end

  # dendral/conductor#671: the change failure rate reads the result of each CI job of master. A stub stands in for
  # Gitea, since no recorded merge commit holds each state.
  test "merge_statuses gives the result of each CI job that ended, and none of a job that runs or was cancelled" do
    status = fn context, state, description, url ->
      %{
        "context" => context,
        "status" => state,
        "description" => description,
        "target_url" => url
      }
    end

    job = fn name, state, description ->
      status.(name, state, description, "/dendral/conductor/actions/runs/7/jobs/1")
    end

    statuses = [
      job.("PR QA / laws (push)", "failure", "Failing after 9m"),
      job.("PR QA / suite (push)", "success", "Successful in 5m"),
      job.("PR QA / law-mutants (push)", "skipped", "Has been skipped"),
      job.("PR QA / e2e (push)", "pending", "Has started running"),
      job.("Publish / publish (push)", "failure", "Canceled after 3s"),
      # A smoke test that a script posts, and Conductor's own status, are no CI job.
      status.("smoke", "failure", "HTTP 500", ""),
      status.("conductor/Shipped", "failure", "", "")
    ]

    Test.stub(Gitea, fn conn ->
      assert conn.request_path == "/api/v1/repos/dendral/conductor/commits/c1/status"
      Test.json(conn, %{"statuses" => statuses})
    end)

    assert {:ok, read} = Route.cassette(fn -> Gitea.merge_statuses("conductor#1", "c1") end)
    assert read.ci == "failure"

    # A cancelled job has no result (conductor#777).
    assert read.failed == ["PR QA / laws (push)", "smoke"]

    assert read.jobs == %{
             "PR QA / laws (push)" => :failed,
             "PR QA / suite (push)" => :passed,
             "PR QA / law-mutants (push)" => :passed
           }
  end

  # Gitea cancels the CI run of a commit of master at a newer commit (conductor#777). A cancelled job has no result, so
  # the Check Shipped gives no verdict on the jobs that are left. A stub stands in for Gitea, as above.
  test "a cancelled job keeps the state of a merge commit pending, unless another status is red" do
    for {others, ci, failed} <- [
          {[], "pending", []},
          {[{"PR QA / laws (push)", "success"}], "pending", []},
          {[{"PR QA / laws (push)", "pending"}], "pending", []},
          {[{"PR QA / laws (push)", "success"}, {"smoke", "failure"}], "failure", ["smoke"]}
        ] do
      statuses =
        for {context, state, description} <- [
              {"PR QA / suite (push)", "failure", "Canceled after 3s"}
              | for({context, state} <- others, do: {context, state, ""})
            ],
            do: %{
              "context" => context,
              "status" => state,
              "description" => description,
              "target_url" => "/dendral/conductor/actions/runs/7/jobs/1"
            }

      Test.stub(Gitea, &Test.json(&1, %{"statuses" => statuses}))

      assert {:ok, %{ci: ^ci, failed: ^failed}} =
               Route.cassette(fn -> Gitea.merge_statuses("conductor#1", "c1") end)
    end
  end

  test "reads the column of a Card from the columns of the Conductor project" do
    with_gitea_stub("gitea_column_build", fn ->
      assert Gitea.column("conductor#17") == {:ok, "Build"}
    end)
  end

  test "a Card in no column of the Conductor project is not in the project" do
    with_gitea_stub("gitea_merge_other_project", fn ->
      assert Gitea.column("harness#564") == {:error, :not_in_project}
    end)
  end

  # dendral/conductor#54: the Gitea Adapter posts the result of a Check as a commit status. Recorded on Sat 2026-12-05
  # on the first commit of the pull request of conductor#54, while its CI ran, so the Check CIEnded failed then.
  @own_commit "c56999d4ea00448862b98baf98d39a49f8999d3d"

  test "posts the result of a Check on a commit as the status conductor/<Check>" do
    with_gitea_stub("gitea_post_status", fn ->
      assert Gitea.post_status("conductor#54", @own_commit, "CIEnded", :fail) == :ok
    end)

    assert [{"POST", uri, body}] = requests("gitea_post_status")
    assert uri =~ "/repos/dendral/conductor/statuses/#{@own_commit}"

    assert body == %{
             "context" => "conductor/CIEnded",
             "state" => "failure",
             "description" => "fail"
           }
  end

  # Gitea's combined state of the commit is `failure`, from the status conductor/CIEnded; the CI jobs still ran.
  test "the CI result of a pull request leaves out the conductor/ statuses that Gitea counts in its combined state" do
    with_gitea_stub("gitea_pull_request_own_status", fn ->
      assert {:ok, %{number: 240, head: @own_commit, ci: "pending"}} =
               Gitea.pull_request("conductor#54")
    end)

    [status] =
      for %{"request" => %{"uri" => uri}, "response" => %{"body_json" => body}} <-
            read("gitea_pull_request_own_status")["interactions"],
          String.ends_with?(uri, "/status"),
          do: body

    assert %{"state" => "failure", "statuses" => statuses} = status

    assert %{"status" => "failure"} = Enum.find(statuses, &(&1["context"] == "conductor/CIEnded"))
  end

  # dendral/conductor#341: the tool ci_log reads the log of each failed CI job with Conductor's own token. The status
  # answer is the recorded one of conductor#108 (test/cassettes/gitea_pull_request_failed.json). The answers of the jobs
  # of run 17017 and of the log of job 20722 are the real Gitea's, which the Engineer of conductor#341 read on Tue
  # 2026-12-08 with the Gitea MCP tool of its session, since an Engineer holds no Gitea token: the log is Gitea's text,
  # all 15,133 bytes, and the jobs answer holds the fields of each job that the tool gives. To record them with
  # Conductor's own calls, delete test/cassettes/gitea_failed_job_logs.json and run this test with RECORD_CASSETTES=1
  # and the Gitea tokens.
  test "reads the log of each failed CI job of a commit: the jobs of its run, then the job's log" do
    with_gitea_stub("gitea_failed_job_logs", fn ->
      assert {:ok, [%{name: "PR current / pr-current (pull_request)", log: log}]} =
               Gitea.failed_job_logs("conductor#108", "7942df97342fcd90d16040095c314c3058241d07")

      assert log =~ "this PR is behind master: merge or rebase master"
      assert byte_size(log) == 15_133
    end)

    assert for({"GET", uri, _body} <- requests("gitea_failed_job_logs"), do: URI.parse(uri).path) ==
             [
               "/api/v1/repos/dendral/conductor/commits/7942df97342fcd90d16040095c314c3058241d07/status",
               "/api/v1/repos/dendral/conductor/actions/runs/17017/jobs",
               "/api/v1/repos/dendral/conductor/actions/jobs/20722/logs"
             ]
  end

  # dendral/conductor#670: the jobs of run 24909, a real run of PR QA that a push cancelled. The Engineer read the
  # answer on Fri 2026-12-25 with the Gitea MCP tool of its session, since an Engineer holds no Gitea token. It
  # holds the fields of each job that the tool gives, so not `run_attempt`. To record it with Conductor's own call,
  # delete test/cassettes/gitea_ci_jobs.json and run this test with RECORD_CASSETTES=1 and the Gitea tokens. The
  # list of the runs has no recording yet: the doc of `ci_run/5` of the Gitea twin says why.
  test "reads the jobs of a real run: jobs that ended, that a push cancelled, and that never started" do
    with_gitea_stub("gitea_ci_jobs", fn ->
      assert {:ok, jobs} = Gitea.ci_jobs(%{repo: "conductor", id: 24_909})

      assert Enum.map(jobs, & &1.name) ==
               ~w(lint-workflows image laws law-mutants checks e2e-1 e2e-2 e2e suite test)

      assert Enum.all?(jobs, &(&1.status == :done and not &1.again?))
      by_name = Map.new(jobs, &{&1.name, &1})

      assert %{conclusion: "success", started_at: 1_798_243_393, ended_at: 1_798_243_654} =
               by_name["laws"]

      assert %{conclusion: "cancelled", started_at: 1_798_243_420} = by_name["e2e-1"]

      # Gitea writes the start 1970-01-01 for a job that a push cancelled before it started.
      assert %{conclusion: "cancelled", started_at: nil, ended_at: 1_798_243_673} = by_name["e2e"]
    end)
  end

  # dendral/conductor#341: the read of the jobs of the run comes before the read of the log; a failed read of the jobs
  # or of the log fails the read. The Gitea twin holds one red CI job, run 1 and job 1.
  test "a failed read of the jobs of the run or of the log fails the read of the CI logs" do
    Twin.new_org()
    card = Twin.add_card()
    Twin.open_pull_request(card, "c0ffee1")
    Twin.ci(card, "failure")

    assert Gitea.failed_job_logs(card, "c0ffee1") ==
             {:ok, [%{name: "PR QA / test (pull_request)", log: "1 test, 1 failure\n"}]}

    Twin.fail(card, :run_jobs, 500)
    assert {:error, "Gitea answered 500: " <> _body} = Gitea.failed_job_logs(card, "c0ffee1")

    Twin.fail(card, :job_logs, 500)
    assert {:error, "Gitea answered 500: " <> _body} = Gitea.failed_job_logs(card, "c0ffee1")
  end

  # dendral/conductor#341: the status links a job by its address; Conductor reads the log only of a job that the run
  # names, so a status with a stale link reads no other job's log.
  test "a run that names no job of the status's link fails the read of the CI logs" do
    Test.stub(Gitea, fn conn ->
      body =
        if String.ends_with?(conn.request_path, "/status"),
          do: %{
            "statuses" => [
              %{
                "context" => "PR QA / test (pull_request)",
                "status" => "failure",
                "description" => "",
                "target_url" => "/dendral/conductor/actions/runs/5/jobs/9"
              }
            ]
          },
          else: %{"jobs" => [%{"id" => 8}], "total_count" => 1}

      Test.json(conn, body)
    end)

    assert Route.cassette(fn -> Gitea.failed_job_logs("conductor#1", "c0ffee1") end) ==
             {:error, "Gitea names no job 9 in the run 5"}
  end

  # dendral/conductor#341: a read of a log that gets no answer at all, such as on a dropped connection, is an error
  # answer, not a crash.
  test "a read of a job's log that gets no answer fails the read of the CI logs" do
    Test.stub(Gitea, fn conn ->
      cond do
        String.ends_with?(conn.request_path, "/logs") ->
          Test.transport_error(conn, :econnrefused)

        String.ends_with?(conn.request_path, "/status") ->
          Test.json(conn, %{
            "statuses" => [
              %{
                "context" => "PR QA / test (pull_request)",
                "status" => "failure",
                "description" => "",
                "target_url" => "/dendral/conductor/actions/runs/5/jobs/9"
              }
            ]
          })

        true ->
          Test.json(conn, %{"jobs" => [%{"id" => 9}], "total_count" => 1})
      end
    end)

    assert {:error, "Gitea gave no answer: " <> _reason} =
             Route.cassette(fn -> Gitea.failed_job_logs("conductor#1", "c0ffee1") end)
  end

  # dendral/conductor#737: so is a dropped connection at the read of the jobs of the run, which comes first.
  test "a read of the jobs of a run that gets no answer gives an error, not a crash" do
    Test.stub(Gitea, &Test.transport_error(&1, :econnrefused))
    job = %{name: "PR QA / test", address: "/dendral/conductor/actions/runs/5/jobs/9"}

    assert {:error, "Gitea gave no answer: " <> _reason} =
             Route.cassette(fn -> Gitea.job_log("conductor#1", job) end)
  end

  # dendral/conductor#160: each Card's pull request comes from Gitea's own link, the `pull_ref` item of the Card's
  # timeline with `ref_action` `closes`. Recorded with read-only calls on Fri 2026-12-04.

  test "reads the merged pull request that Gitea links to the Card, with the CI result of its newest commit" do
    with_gitea_stub("gitea_pull_request_merged", fn ->
      {:ok, read} = Gitea.pull_request("conductor#15")

      assert {:ok, Map.delete(read, :timeline)} ==
               {:ok,
                %{
                  number: 16,
                  head: "5f2993ba3c06477a55c7603467fdb48cdcbd599f",
                  ci: "success",
                  merged: true,
                  unlinked: nil,
                  behind: nil,
                  title:
                    "A Card moves from Draft to Done through every part of the Conductor loop",
                  mergeable: true,
                  ci_commit: "5f2993ba3c06477a55c7603467fdb48cdcbd599f",
                  base: "2df73c4ab945578269b8137bb547f24131878098",
                  reported: [
                    "PR current / pr-current (pull_request)",
                    "PR QA / lint-workflows (pull_request)",
                    "Secret Scan / secret-scan (pull_request)",
                    "Code Scan / code-scan (pull_request)",
                    "PR QA / test (pull_request)"
                  ],
                  red_jobs: [],
                  # No CI job of the head runs, and each one ended at the time Gitea stamped on its status
                  # (conductor#673).
                  running: [],
                  ended: %{
                    "PR current / pr-current (pull_request)" =>
                      DateTime.to_unix(~U[2026-11-28 18:58:23Z]),
                    "PR QA / lint-workflows (pull_request)" =>
                      DateTime.to_unix(~U[2026-11-28 18:58:24Z]),
                    "Secret Scan / secret-scan (pull_request)" =>
                      DateTime.to_unix(~U[2026-11-28 18:58:27Z]),
                    "Code Scan / code-scan (pull_request)" =>
                      DateTime.to_unix(~U[2026-11-28 18:59:05Z]),
                    "PR QA / test (pull_request)" => DateTime.to_unix(~U[2026-11-28 18:59:16Z])
                  },
                  # The commit that the merge made on master (conductor#514).
                  merge_commit: "9da63d71ae17251ca91f8e7898857533d9917f17",
                  # A merged pull request waits on no CI, so the read gives no push time (conductor#533).
                  pushed_at: nil,
                  # The newest time that Gitea stamped on the green CI jobs of the head (conductor#537).
                  green_at: DateTime.to_unix(~U[2026-11-28 18:59:16Z]),
                  # CI on the head is green, so the read gives no failed commits, with no call (conductor#544).
                  failed: nil
                }}
    end)
  end

  # dendral/conductor#122: recorded with read-only calls on Sat 2026-12-05: the CI files of conductor at the base commit
  # of pull request 112 (test/cassettes/gitea_pull_request_failed.json).
  test "reads the checks that the CI files of a commit require of a pull request" do
    with_gitea_stub("gitea_pull_request_failed", fn ->
      assert {:ok, required} =
               Gitea.required_checks(
                 "conductor",
                 "4bc6146c9746c15835465594843c9f209050e9c4",
                 :unknown
               )

      assert "PR QA / test (pull_request)" in required
      assert "Secret Scan / secret-scan (pull_request)" in required
      assert "Code Scan / code-scan (pull_request)" in required
      assert "PR current / pr-current (pull_request)" in required
    end)
  end

  # A folder in `.gitea/workflows` is no CI file, and a CI file that Gitea no longer finds gives no check.
  test "the checks of CI files leave out a folder and a file that is gone" do
    stub_workflows(fn
      ".gitea/workflows" ->
        {200, [%{"type" => "dir", "name" => "old", "path" => ".gitea/workflows/old"}, @gone]}

      _gone ->
        {404, %{"message" => "object does not exist"}}
    end)

    assert Route.cassette(fn -> Gitea.required_checks("conductor", "c0ffee1", :unknown) end) ==
             {:ok, []}
  end

  test "a failed read of a CI file is an error" do
    stub_workflows(fn
      ".gitea/workflows" -> {200, [@gone]}
      _file -> {500, %{"message" => "busy"}}
    end)

    assert {:error, "Gitea answered 500" <> _rest} =
             Route.cassette(fn -> Gitea.required_checks("conductor", "c0ffee1", :unknown) end)
  end

  # Pull request 120 says `Closes #106` on its first line: the form that Conductor's old rule did not read.
  test "reads the pull request that says Closes #<n>, as Gitea links it" do
    with_gitea_stub("gitea_pull_request_linked", fn ->
      assert {:ok, %{number: 120, merged: true, unlinked: nil}} =
               Gitea.pull_request("conductor#106")
    end)

    assert "closes" in ref_actions("gitea_pull_request_linked")
  end

  # Pull request 144 said `Closes #141`, and an edit made it `Closes conductor#141.`: Gitea set its link to `neutered`,
  # and its merge did not close conductor#141.
  test "a pull request whose link Gitea set to neutered is not the Card's pull request" do
    with_gitea_stub("gitea_pull_request_neutered", fn ->
      assert {:ok, %{number: nil, unlinked: nil}} = Gitea.pull_request("conductor#141")
    end)

    assert ref_actions("gitea_pull_request_neutered") == ["neutered"]
  end

  # app-template#28 has two pull requests that Gitea links with `closes`, 29 and 32, and one that only names it (47).
  test "of many linked pull requests, the merged one with the highest number counts, and a mere reference does not" do
    with_gitea_stub("gitea_pull_request_hold", fn ->
      assert {:ok, %{number: 32, timeline: timeline}} = Gitea.pull_request("app-template#28")

      # The recorded timeline names the account of each move and of each comment (conductor#740).
      assert %{by: "franco", comment: nil} in timeline
      assert %{by: "dendral-tech-lead", comment: nil} in timeline

      # A recorded label item names its label, with the account that set it (conductor#759).
      assert %{by: "dendral-tech-lead", label: "Building"} in timeline

      assert %{by: "dendral-tech-lead", comment: "<!-- card-adopted " <> _text} =
               Enum.find(timeline, & &1[:comment])
    end)

    assert Enum.sort(ref_actions("gitea_pull_request_hold")) == ["closes", "closes", "none"]
  end

  # dendral/conductor#425: built on Sat 2026-12-12 from read-only reads of the real Gitea through the Gitea MCP server
  # (conductor#454 and its milestone 4 "Usability"), since the Engineer's session held no Gitea token for
  # RECORD_CASSETTES=1. It keeps the answer fields that the Adapter and the twin Contract read.
  test "reads the id of the milestone that holds a Card" do
    with_gitea_stub("gitea_card_milestone", fn ->
      assert {:ok, %{milestone: 4, state: "closed"}} = Gitea.card("conductor#454")
    end)

    with_gitea_stub("gitea_card", fn ->
      assert {:ok, %{milestone: nil}} = Gitea.card("conductor#84")
    end)
  end

  # dendral/conductor#505: every Gitea link that Conductor writes names the public host of Gitea (`public_url` in
  # config/test.exs: https://git.dendral.net). Conductor calls Gitea at `url`, which opens only on the workstation, so
  # each request names the public host in `Host` and its scheme in `X-Forwarded-Proto`: Gitea, with
  # `PUBLIC_URL_DETECTION=auto`, builds each link of its answer from them. A link that Conductor builds itself starts
  # with the public url too.
  describe "every Gitea link that Conductor writes names the public host" do
    test "each request goes to the url of config, and names the public host for the links of Gitea's answer" do
      test = self()

      Test.stub(Gitea, fn conn ->
        send(
          test,
          {:request, conn.host, conn.port, Conn.get_req_header(conn, "host"),
           Conn.get_req_header(conn, "x-forwarded-proto")}
        )

        Test.json(conn, %{"number" => 505, "state" => "open", "body" => ""})
      end)

      assert {:ok, %{state: "open"}} = Route.cassette(fn -> Gitea.card("conductor#505") end)
      assert_received {:request, "127.0.0.1", 3000, ["git.dendral.net"], ["https"]}
    end

    test "the link of a Card names the public host" do
      assert Gitea.card_link("conductor#505") ==
               "https://git.dendral.net/dendral/conductor/issues/505"
    end

    test "the address of a milestone page names the public host" do
      Test.stub(Gitea, fn conn ->
        body =
          if conn.request_path =~ "/orgs/",
            do: [%{"name" => "conductor"}],
            else: [%{"id" => 4, "title" => "Usability", "open_issues" => 1, "closed_issues" => 2}]

        Test.json(conn, if(conn.request_path =~ "/milestones/", do: hd(body), else: body))
      end)

      Route.cassette(fn ->
        assert {:ok, %{url: url}} = Gitea.milestone("conductor", "4")
        assert url == "https://git.dendral.net/dendral/conductor/milestone/4"

        assert {:ok, [%{url: ^url}]} = Gitea.milestones()
      end)
    end
  end

  # dendral/conductor#425: built by hand in the form of Gitea's answer to an edit of a milestone (200, with the
  # milestone), from the read of the milestone 4 "Usability": a recorded close would close the real milestone.
  test "closes a milestone" do
    with_gitea_stub("gitea_close_milestone", fn ->
      assert Gitea.close_milestone("conductor", 4) == :ok
    end)

    assert [{"PATCH", uri, %{"state" => "closed"}}] = requests("gitea_close_milestone")
    assert uri =~ ~r{/repos/dendral/conductor/milestones/4\z}
  end

  # dendral/conductor#66: recorded with a read-only call on the pull request of conductor#66 itself, while its CI ran.
  # dendral/conductor#533: "No CI started after" runs from the time Gitea saw the newest push. Gitea writes a
  # `pull_push` item of the pull request's timeline at each push after its open. It writes none for the commits that
  # open it. So an open pull request with no such item gives the time it opened. The Engineer added the timeline answer
  # of pull request 67 in test/cassettes/gitea_pull_request_pending.json by hand: a new recording needs the Gitea tokens.
  test "reads the time of the newest push of an open pull request, its open time with no later push" do
    with_gitea_stub("gitea_pull_request_pending", fn ->
      assert {:ok, %{pushed_at: pushed_at}} = Gitea.pull_request("conductor#66")
      assert pushed_at == DateTime.to_unix(~U[2026-12-02 00:06:36Z])
    end)
  end

  # conductor#533: test/cassettes/gitea_pull_request_bad_push_time.json is a hand-made copy of the pending cassette. Its
  # timeline holds one `pull_push` item with a malformed time.
  test "reads a malformed push time as no push time, and the read of the pull request still succeeds" do
    with_gitea_stub("gitea_pull_request_bad_push_time", fn ->
      assert {:ok, %{ci: "pending", pushed_at: nil}} = Gitea.pull_request("conductor#66")
    end)
  end

  test "reads a pending CI on the newest commit, and CIEnded gives Wait on it, so Conductor waits" do
    with_gitea_stub("gitea_pull_request_pending", fn ->
      assert {:ok, %{ci: "pending"} = pull_request} = Gitea.pull_request("conductor#66")
      assert CIEnded.check(%{pull_request: pull_request}) == :wait
    end)
  end

  # dendral/conductor#108: recorded after a close and reopen of the pull request of conductor#108. CI's concurrency rule
  # cancelled the older runs on its newest commit, and Gitea's combined state of the commit was `failure`.
  test "reads a cancelled run as a pending CI, so Conductor waits for the newer run" do
    with_gitea_stub("gitea_pull_request_cancelled", fn ->
      assert {:ok, %{ci: "pending"} = pull_request} =
               Gitea.pull_request("conductor#108")

      assert CIEnded.check(%{pull_request: pull_request}) == :wait
    end)

    assert read("gitea_pull_request_cancelled")["interactions"]
           |> Enum.any?(&match?(%{"response" => %{"body_json" => %{"state" => "failure"}}}, &1))
  end

  # dendral/conductor#108: recorded after a CI run on the newest commit of the pull request of conductor#108, which was
  # behind master: the `PR current` job failed, and the `PR QA / laws` job was still pending.
  # conductor#544: the answer of the commits of the pull request is hand-made, as a new recording needs the Gitea
  # tokens. It lists the head alone, whose parent is the merge base.
  test "reads a job that failed as a red CI, also while another job is pending" do
    with_gitea_stub("gitea_pull_request_failed", fn ->
      assert {:ok, %{ci: "failure", number: 112, failed: failed}} =
               Gitea.pull_request("conductor#108")

      assert failed == ["7942df97342fcd90d16040095c314c3058241d07"]
    end)

    assert Enum.any?(recorded_statuses("gitea_pull_request_failed"), &(&1["status"] == "pending"))
  end

  # dendral/conductor#108: the statuses of the cancelled cassette, with those of the failed cassette. A job that really
  # failed keeps the CI red next to a cancelled run.
  test "reads a cancelled run next to a job that failed as a red CI" do
    statuses =
      recorded_statuses("gitea_pull_request_cancelled") ++
        recorded_statuses("gitea_pull_request_failed")

    # The red jobs hold the job that failed, and no cancelled one (conductor#737).
    with_statuses(statuses, fn ->
      assert {:ok, %{ci: "failure", red_jobs: [%{name: name}]}} =
               Gitea.pull_request("conductor#108")

      assert name == "PR current / pr-current (pull_request)"
    end)
  end

  # dendral/conductor#103 and dendral/conductor#108: the statuses of the cancelled cassette, with those of the `hold`
  # cassette of app-template#28. The `hold` status failed, but no Gitea Actions job wrote it, so it does not count, and
  # the cancelled run is still no result.
  test "reads a cancelled run next to a failed status that no job wrote as a pending CI" do
    statuses =
      recorded_statuses("gitea_pull_request_cancelled") ++
        Enum.filter(recorded_statuses("gitea_pull_request_hold"), &(&1["context"] == "hold"))

    with_statuses(statuses, fn ->
      assert {:ok, %{ci: "pending"}} = Gitea.pull_request("conductor#108")
    end)
  end

  # dendral/conductor#108: the statuses of the cancelled cassette with no pending check, as after a cancel by hand: no
  # newer run goes on, so the CI is red and the Engineer hears of it.
  test "reads a cancelled run with no pending check as a red CI" do
    statuses =
      Enum.reject(recorded_statuses("gitea_pull_request_cancelled"), &(&1["status"] == "pending"))

    with_statuses(statuses, fn ->
      assert {:ok, %{ci: "failure"}} = Gitea.pull_request("conductor#108")
    end)
  end

  # dendral/conductor#544: the failed commits come from the commit statuses of each commit of the pull request.
  describe "the failed commits of a pull request" do
    setup do
      Twin.new_org()
      card = Twin.add_card()
      Twin.open_pull_request(card, "c0ffee1")
      Twin.ci(card, "failure")
      {:ok, card: card}
    end

    test "are each commit whose CI failed, oldest first, and leave out a green commit", %{
      card: card
    } do
      push(card, "c0ffee2", "success")
      Twin.merge_master(card, "c0ffee3")
      Twin.ci(card, "failure")

      assert {:ok, %{failed: ["c0ffee1", "c0ffee3"]}} = Gitea.pull_request(card)
    end

    test "are nil while CI on the newest commit passes or runs, with no read of the commits", %{
      card: card
    } do
      for ci <- ["success", "pending"] do
        push(card, "c0ffee-#{ci}", ci)
        Twin.fail(card, :pull_commits, 500)
        assert {:ok, %{failed: nil}} = Gitea.pull_request(card)
        # The fault waits for the next call: no read used it.
        assert Twin.fault(card, :pull_commits) == 500
      end
    end

    # The data state `error`: Gitea writes it for a job that could not run. It is red, as `failure` is.
    test "error head: a head whose CI gave an error is red, and names each red commit", %{
      card: card
    } do
      push(card, "c0ffee2", "error")

      assert {:ok, %{ci: "failure", failed: ["c0ffee1", "c0ffee2"]}} = Gitea.pull_request(card)
    end

    test "error older commit: an older commit whose CI gave an error counts as failed", %{
      card: card
    } do
      Twin.ci(card, "error")
      push(card, "c0ffee2", "failure")

      assert {:ok, %{failed: ["c0ffee1", "c0ffee2"]}} = Gitea.pull_request(card)
    end

    test "a failed read of the commits fails the read of the pull request", %{card: card} do
      Twin.fail(card, :pull_commits, 500)
      assert {:error, _why} = Gitea.pull_request(card)
    end
  end

  defp push(card, head, ci) do
    Twin.push(card, head, "")
    Twin.ci(card, ci)
  end

  # Pull request 74 names conductor#70 with no close keyword: Gitea links it with `none`.
  test "a Card that no pull request closes has no pull request" do
    with_gitea_stub("gitea_pull_request_none", fn ->
      assert {:ok, %{number: nil, unlinked: nil}} = Gitea.pull_request("conductor#70")
    end)
  end

  test "a Gitea answer other than 200 is an error that names it" do
    with_gitea_stub("gitea_pull_request_unknown_repo", fn ->
      assert {:error, "Gitea answered 404: " <> _message} =
               Gitea.pull_request("nosuchrepo#1")
    end)
  end

  # The recorded pull request of conductor#15 is merged: the merge is done, so it succeeds and posts nothing
  # (conductor#307).
  test "the merge of a Card whose pull request is merged succeeds and merges nothing" do
    with_gitea_stub("gitea_merge_no_open_pull", fn ->
      assert Gitea.merge("conductor#15", "c0ffee1") == :ok
    end)

    assert Enum.all?(requests("gitea_merge_no_open_pull"), &(elem(&1, 0) == "GET"))
  end

  # dendral/conductor#19 and #160: both merges were recorded with the reviewer's token on throwaway pull request 184,
  # from cassette-branch into cassette-master, which Gitea links to conductor#19: first at the older commit A, then at
  # the newest commit B.
  #
  # Conductor's merge request body is unchanged, so the recorded Gitea answers still replay (conductor#390): the replay
  # matches each request on its body (Cassette.options/2), and each merge test checks the whole recorded body, so a new
  # field such as a branch delete fails here. Gitea's repo setting deletes the branch at a merge instead.

  test "the merge at the newest commit merges the pull request" do
    with_gitea_stub("gitea_merge_ok", fn ->
      assert Gitea.merge("conductor#19", "1c37893abcdee6491443bcdca230627d3021d1f5") ==
               :ok
    end)

    assert [{"POST", uri, body}] =
             Enum.filter(requests("gitea_merge_ok"), &(elem(&1, 0) == "POST"))

    assert uri =~ ~r{/repos/dendral/conductor/pulls/184/merge\z}

    assert body == %{
             "Do" => "merge",
             "head_commit_id" => "1c37893abcdee6491443bcdca230627d3021d1f5"
           }
  end

  # The recording holds Gitea's own refusal of the older commit, its head check, which still guards a push between the
  # read and the merge (conductor#408). Conductor sees the newer commit in its read, and sends no merge (conductor#728).
  test "the merge at an older commit gives :head_moved, and Gitea's head check refused the recorded one" do
    head = "b19f879dc7daf057d3f96c5f29d69b1734cea95f"
    newer = "1c37893abcdee6491443bcdca230627d3021d1f5"

    with_gitea_stub("gitea_merge_refused_head", fn ->
      assert Gitea.merge("conductor#19", head) == {:error, {:head_moved, head, newer}}
    end)

    assert [%{"request" => %{"body_json" => body}, "response" => refusal}] =
             Enum.filter(
               read("gitea_merge_refused_head")["interactions"],
               &(&1["request"]["method"] == "POST")
             )

    assert body == %{"Do" => "merge", "head_commit_id" => head}

    assert %{"status" => 409, "body_json" => %{"message" => "head out of date" <> _rest}} =
             refusal
  end

  # dendral/conductor#20: the board reconcile lists the Cards of a column, labels a Card and moves it. The label and
  # the move were recorded on conductor#21, a throwaway issue on the Conductor board, which was taken off the board and
  # closed after the recording.

  test "lists the Cards of one column of the Conductor project" do
    with_gitea_stub("gitea_cards_in_build", fn ->
      assert Gitea.cards_in("Build") == {:ok, ["conductor#20"]}
    end)
  end

  test "a column the Conductor project does not have is an error that names it" do
    with_gitea_stub("gitea_cards_in_build", fn ->
      assert Gitea.cards_in("Ready") == {:error, {:no_column, "Ready"}}
    end)
  end

  test "adds the Building label to a Card by the label's name" do
    with_gitea_stub("gitea_add_label", fn ->
      assert Gitea.add_label("conductor#21", "Building") == :ok
    end)

    assert [{"POST", uri, %{"labels" => ["Building"]}}] = requests("gitea_add_label")
    assert uri =~ ~r{/repos/dendral/conductor/issues/21/labels\z}
  end

  # dendral/conductor#84: recorded with a read-only call on conductor#84 itself.
  test "reads the text of a Card and the names of its labels" do
    with_gitea_stub("gitea_card", fn ->
      assert {:ok, %{body: body, labels: labels, state: state}} = Gitea.card("conductor#84")
      assert body =~ "### Story"
      # conductor#171: the state of the issue, which Stop Rule 1 reads.
      assert state == "open"
      assert "Building" in labels
    end)
  end

  # dendral/conductor#84: recorded with a read-only call on merged pull request 85, of conductor#64.
  test "reads the paths of the files that a pull request changes" do
    with_gitea_stub("gitea_changed_files", fn ->
      assert {:ok, files} = Gitea.changed_files("conductor#64", 85)
      assert "lib/conductor/core/command_picker.ex" in files
    end)
  end

  # dendral/conductor#84: recorded once on conductor#84 itself; the comment says that it is this recording.
  test "writes a comment on a Card" do
    with_gitea_stub("gitea_add_comment", fn ->
      assert Gitea.add_comment("conductor#84", @recorded_comment) == :ok
    end)

    assert [{"POST", uri, %{"body" => @recorded_comment}}] = requests("gitea_add_comment")
    assert uri =~ ~r{/repos/dendral/conductor/issues/84/comments\z}
  end

  # dendral/conductor#165: recorded with two read-only calls: the account of the read token, then the comments of
  # conductor#58, which that account wrote.
  test "reads the comments that the account of the read token wrote on a Card" do
    with_gitea_stub("gitea_comments", fn ->
      assert {:ok, [comment]} = Gitea.comments("conductor#58")
      assert comment =~ "Stop: Fri 2026-12-04, 11:40 AM EST"
    end)

    assert [{"GET", user, _none}, {"GET", comments, _no_body}] = requests("gitea_comments")
    assert user =~ ~r{/api/v1/user\z}
    assert comments =~ ~r{/repos/dendral/conductor/issues/58/comments\z}
  end

  # dendral/conductor#57: recorded with two read-only calls on Sat 2026-12-05: the comments of conductor#212, then the
  # comments of its merged pull request 268, which has none. Gitea keeps the comments of a pull request on its issue.
  test "reads every comment on a Card and on its pull request, of any account, with its id and its place" do
    with_gitea_stub("gitea_discussion", fn ->
      assert {:ok, comments} = Gitea.discussion("conductor#212", 268)

      assert [
               %{id: 47_861, on: :card, body: "Approved: \"Yes, add them.\"" <> _rest} = first
               | _more
             ] =
               comments

      # The time of the last write of the comment (conductor#760).
      assert first.written_at == "2026-12-05T19:08:41Z"

      assert Enum.all?(comments, &(&1.on == :card))
      assert Enum.any?(comments, &(&1.body =~ "<!-- from=engineer conductor#212 -->"))
    end)

    assert [{"GET", on_card, _none}, {"GET", on_pull_request, _no_body}] =
             requests("gitea_discussion")

    assert on_card =~ ~r{/repos/dendral/conductor/issues/212/comments\z}
    assert on_pull_request =~ ~r{/repos/dendral/conductor/issues/268/comments\z}
  end

  test "a Card with no pull request reads the comments on the Card only" do
    with_gitea_stub("gitea_discussion", fn ->
      assert {:ok, [_first | _more]} = Gitea.discussion("conductor#212", nil)
    end)
  end

  # dendral/conductor#165: recorded with a read-only call on merged pull request 176; its second line of the first hunk
  # changes line 54 of ROADMAP-GRAPH.md.
  test "reads the diff of a pull request, whose new lines the code review can name" do
    with_gitea_stub("gitea_diff", fn ->
      assert {:ok, diff} = Gitea.diff("conductor#173", 176)
      assert diff =~ "diff --git a/ROADMAP-GRAPH.md b/ROADMAP-GRAPH.md"
      lines = Diff.lines(diff)
      assert "ROADMAP-GRAPH.md:54" in lines
      refute "ROADMAP-GRAPH.md:58" in lines
    end)
  end

  # dendral/conductor#198: recorded with one read-only call: the archive of the first commit of conductor, whose 113
  # files are small. Gitea puts each path under `conductor/`, which the read takes off. The cassette's email filter
  # changed 9 bytes of the gzipped answer that looked like an address, so the cassette holds the answer as Gitea sent
  # it; its files hold no email address and no token.
  @first_commit "c563242bb2ca9de002dfa93d7f2b6d97fc5e6ec4"

  test "reads the files of a commit from its archive, each with its path from the root of the repo" do
    with_gitea_stub("gitea_archive", fn ->
      assert {:ok, files} = Gitea.archive("conductor", @first_commit)
      assert length(files) == 113
      assert {"mix.exs", text} = List.keyfind(files, "mix.exs", 0)
      assert text =~ "defmodule Conductor.MixProject"
      assert List.keymember?(files, ".claude/settings.json", 0)
    end)

    assert [{"GET", uri, _no_body}] = requests("gitea_archive")
    assert uri =~ ~r{/repos/dendral/conductor/archive/#{@first_commit}\.tar\.gz\z}
  end

  # dendral/conductor#198: an answer that is no gzipped tar is an error that names the archive, not a crash.
  test "an archive that is no gzipped tar is an error" do
    Test.stub(Gitea, &Conn.send_resp(&1, 200, "not a tar"))

    assert {:error, {:archive, _reason}} =
             Route.cassette(fn -> Gitea.archive("conductor", "c0ffee1") end)
  end

  test "moves a Card into a column by the global id of its issue" do
    with_gitea_stub("gitea_move", fn ->
      assert Gitea.move("conductor#21", "Build") == :ok
    end)

    assert [{"POST", uri, %{"column_id" => 22}}] =
             Enum.filter(requests("gitea_move"), &(elem(&1, 0) == "POST"))

    assert uri =~ ~r{/orgs/dendral/projects/5/issues/2305/move\z}
  end

  test "sends no move for a Card in the column already" do
    with_gitea_stub("gitea_move_same_column", fn ->
      assert Gitea.move("conductor#20", "Build") == :ok
    end)

    assert Enum.all?(requests("gitea_move_same_column"), &(elem(&1, 0) == "GET"))
  end

  test "moves nothing for a Card of another project, and the error names the project" do
    with_gitea_stub("gitea_merge_other_project", fn ->
      assert Gitea.move("harness#564", "Done") ==
               {:error, {:not_in_project, "Conductor"}}
    end)
  end

  # dendral/conductor#77: the add of a Card that is in no column. Its Engineer recorded it on conductor#91 (global id
  # 2545), a throwaway Card: first in no column, then in Draft right after the add. The Engineer took it off the Board
  # and closed it after the recording. The Card in Build is conductor#77 itself, recorded with reads only.

  test "adds a Card in no column to a column by the global id of its issue, not its number" do
    with_gitea_stub("gitea_add_draft", fn ->
      assert Gitea.add("conductor#91", "Draft") == :ok
    end)

    requests = requests("gitea_add_draft")

    assert Enum.any?(
             requests,
             &match?(
               {"GET", "http://127.0.0.1:3000/api/v1/repos/dendral/conductor/issues/91", _},
               &1
             )
           )

    assert [{"POST", uri, ""}] = Enum.filter(requests, &(elem(&1, 0) == "POST"))
    assert uri =~ ~r{/orgs/dendral/projects/5/columns/21/issues/2545\z}
  end

  test "sends no add for a Card in the column already" do
    with_gitea_stub("gitea_add_same_column", fn ->
      assert Gitea.add("conductor#91", "Draft") == :ok
    end)

    assert Enum.all?(requests("gitea_add_same_column"), &(elem(&1, 0) == "GET"))
  end

  test "refuses the add of a Card in another column, and the error names that column" do
    with_gitea_stub("gitea_add_other_column", fn ->
      assert Gitea.add("conductor#77", "Draft") == {:error, {:on_board, "Build"}}
    end)

    assert Enum.all?(requests("gitea_add_other_column"), &(elem(&1, 0) == "GET"))
  end

  test "no cassette holds a token, an Authorization header or an email address other than the filter's" do
    for path <- Path.wildcard("test/cassettes/*.json") do
      name = Path.basename(path, ".json")

      for %{"request" => request} <- read(name)["interactions"],
          do:
            refute(
              Map.has_key?(request["headers"], "authorization"),
              "#{path} holds an Authorization header"
            )

      # The check of a recording (conductor#127) on each recorded request and answer: no address other than the
      # filter's, and no match of a text rule, such as a `token=` that the filter did not redact.
      for interaction <- read(name)["interactions"], do: check!(interaction, name)
    end
  end

  # The `ref_action` of each `pull_ref` item of the timeline that cassette `name` recorded.
  defp ref_actions(name) do
    for %{"request" => %{"uri" => uri}, "response" => %{"body_json" => items}} <-
          read(name)["interactions"],
        String.ends_with?(uri, "/timeline"),
        %{"type" => "pull_ref", "ref_action" => action} <- items,
        do: action
  end

  # The statuses of the combined status answer that cassette `name` recorded.
  defp recorded_statuses(name) do
    Enum.find_value(read(name)["interactions"], fn
      %{"response" => %{"body_json" => %{"statuses" => statuses}}} -> statuses
      _other -> nil
    end)
  end

  # Runs `fun` with the answers of the cancelled cassette, but with `statuses` in its combined status answer, whose
  # state is `failure`, as Gitea's for a commit with a red status.
  defp with_statuses(statuses, fun) do
    interactions = read("gitea_pull_request_cancelled")["interactions"]

    Test.stub(Gitea, fn conn ->
      recorded =
        Enum.find(interactions, fn %{"request" => request} ->
          URI.parse(request["uri"]).path == conn.request_path and
            URI.decode_query(request["query_string"]) == URI.decode_query(conn.query_string)
        end)

      body = recorded["response"]["body_json"]

      body =
        if String.ends_with?(conn.request_path, "/status"),
          do: %{body | "state" => "failure", "statuses" => statuses},
          else: body

      Test.json(conn, body)
    end)

    Route.cassette(fun)
  end

  # Answers each contents read of the Gitea module by `answer`, from the path of the read.
  defp stub_workflows(answer) do
    Test.stub(Gitea, fn conn ->
      [_, path] = String.split(conn.request_path, "/contents/", parts: 2)
      {status, body} = answer.(path)
      conn |> Conn.put_status(status) |> Test.json(body)
    end)
  end
end
