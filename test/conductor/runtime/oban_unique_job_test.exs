defmodule Conductor.Runtime.ObanUniqueJobTest do
  @moduledoc """
  ObanUniqueJob runs the Command module of each Command name it keeps (conductor#64). It runs only the move Card
  Command that carries its column (conductor#79). Each job carries the Reason of its Command, and each run writes one
  entry of the Action log, which never fails the Command (conductor#59).
  """

  # Not async: ObanUniqueJob writes to the shared sandbox.
  use ExUnit.Case, async: false
  use Mimic

  alias Conductor.Adapters.Reviewer.ClaudeCode
  alias Conductor.Commands.MergePullRequest
  alias Conductor.Commands.MoveCard
  alias Conductor.Commands.StartEngineer
  alias Conductor.Commands.TellEngineer
  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Scope
  alias Conductor.Test.APIRequests

  import Ecto.Query, only: [from: 2]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, card: "conductor##{System.unique_integer([:positive])}"}
  end

  # Unit: the params each Command module gets from the job's args.
  test "the merge gets its commit, and the tell gets the red commit", %{card: card} do
    expect(MergePullRequest, :run, record(:merge))

    expect(TellEngineer, :run, record(:tell))

    merge = %{
      "command" => "merge_pull_request",
      "card" => card,
      "fingerprint" => "abc",
      "head" => "abc"
    }

    tell = %{
      "command" => "tell_engineer",
      "card" => card,
      "fingerprint" => "v1:x",
      "commit" => "c0ffee1"
    }

    assert ObanUniqueJob.perform(%Oban.Job{args: merge}) == :ok
    assert ObanUniqueJob.perform(%Oban.Job{args: tell}) == :ok
    assert_received {:merge, %{card: ^card, head: "abc"}}
    assert_received {:tell, %{card: ^card, commit: "c0ffee1"}}
  end

  # Unit: the move gets the column that the Command carries.
  test "a move Card Command moves the Card into the column it carries", %{card: card} do
    for {stage, column} <- [draft: "Draft", build: "Build", review: "Review", done: "Done"] do
      expect(MoveCard, :run, record(:moved))

      job = %{
        "command" => "move_card",
        "card" => card,
        "fingerprint" => "#{card}:#{stage}",
        "column" => column
      }

      assert ObanUniqueJob.perform(%Oban.Job{args: job}) == :ok
      assert_received {:moved, %{card: ^card, column: ^column}}
    end
  end

  # Integration: the API tells a kept Command from a dropped repeat (conductor#97).
  test "a second Command of the same Card, name and fingerprint is dropped, and enqueue/1 says so",
       %{card: card} do
    start = %{command: :start_engineer, card: card, fingerprint: "#{card}:start_engineer"}
    assert ObanUniqueJob.enqueue(start, "A test enqueues it.") == :ok
    assert ObanUniqueJob.enqueue(start, "A test enqueues it.") == :dropped

    assert ObanUniqueJob.enqueue(%{start | fingerprint: "#{card}:other"}, "Another reason.") ==
             :ok
  end

  # conductor#782: the same act of one Card sends the Owner one email in 24 hours.
  test "a Command with once_in is dropped for that time only, and one without it for good", %{
    card: card
  } do
    email = %{
      command: :report_delay,
      card: card,
      fingerprint: "act",
      once_in: 24 * 3600,
      text: ""
    }

    other = %{command: :report_change, card: card, fingerprint: "act", text: ""}

    for command <- [email, other] do
      assert ObanUniqueJob.enqueue(command, "A test.") == :ok
      assert ObanUniqueJob.enqueue(command, "A test.") == :dropped
    end

    age = fn hours ->
      at = DateTime.add(DateTime.utc_now(), -hours * 3600)
      Repo.update_all(Oban.Job, set: [inserted_at: at])
    end

    age.(23)
    assert ObanUniqueJob.enqueue(email, "A test.") == :dropped
    age.(25)
    assert ObanUniqueJob.enqueue(email, "A test.") == :ok
    assert ObanUniqueJob.enqueue(other, "A test.") == :dropped
  end

  # Integration (conductor#464): each Poller pass picks the Stop Command again while the Engineer of a Card whose work
  # is over runs; the fingerprint `<card>:stop_engineer` keeps one job, so the Engineer stops once. This test keeps the
  # rule "A Command runs once per Card and cause".
  test "the Stop Command that each pass picks for a Card whose work is over runs once", %{
    card: card
  } do
    picks =
      for event <- [
            %WorkEnded{card: card, why: :closed, engineer?: true},
            %WorkEnded{card: card, why: :closed, engineer?: true, found?: true},
            %WorkEnded{card: card, why: :closed, engineer?: true, found?: true}
          ],
          command <- CommandPicker.stop(event),
          do: command

    assert [stop, stop, stop] = picks

    assert Enum.map(picks, &ObanUniqueJob.enqueue(&1, "Stopped the Engineer.")) ==
             [:ok, :dropped, :dropped]

    assert [_one] =
             Repo.all(
               from(job in Oban.Job,
                 where: fragment("json_extract(?, '$.card')", job.args) == ^card,
                 where: fragment("json_extract(?, '$.command')", job.args) == "stop_engineer"
               )
             )
  end

  # Unit (conductor#59): the Reason goes with the job, and is no unique key.
  test "the job keeps the Reason, and a second enqueue with another Reason is still dropped", %{
    card: card
  } do
    start = %{command: :start_engineer, card: card, fingerprint: "#{card}:start_engineer"}
    assert ObanUniqueJob.enqueue(start, "Started the Engineer: the Card is in Build.") == :ok

    assert ObanUniqueJob.enqueue(start, "Started the Engineer: the Owner asked through the API.") ==
             :dropped

    assert [%{"reason" => "Started the Engineer: the Card is in Build."}] =
             Repo.all(
               from(job in Oban.Job,
                 where: fragment("json_extract(?, '$.card')", job.args) == ^card,
                 select: job.args
               )
             )
  end

  # Unit (conductor#59): each run writes one entry with its result; a Command that waits writes none.
  test "each run writes one entry of the Action log with its Reason and its result", %{card: card} do
    # Each entry gets the time of the last Clock Fact.
    :ok = APIRequests.clock_fact()

    job = %{
      "command" => "start_engineer",
      "card" => card,
      "fingerprint" => "#{card}:start_engineer",
      "reason" => "Started the Engineer: the Card is in Build."
    }

    for result <- [{:snooze, 5}, {:error, :timeout}, {:cancel, "the Owner decides"}, :ok] do
      expect(StartEngineer, :run, fn %Scope{}, _params -> result end)
      assert ObanUniqueJob.perform(%Oban.Job{args: job}) == result
    end

    # A job that an older release kept has no Reason.
    expect(StartEngineer, :run, fn %Scope{}, _params -> :ok end)
    assert ObanUniqueJob.perform(%Oban.Job{args: Map.delete(job, "reason")}) == :ok

    assert {:ok, actions} = StateKeeper.actions_of(card)

    assert Enum.map(actions, &{&1.command, &1.reason, &1.result}) == [
             {"start_engineer", "Started the Engineer: the Card is in Build.",
              "failed: :timeout"},
             {"start_engineer", "Started the Engineer: the Card is in Build.",
              "stopped: the Owner decides"},
             {"start_engineer", "Started the Engineer: the Card is in Build.", "done"},
             {"start_engineer", "No reason: the job is older than conductor#59.", "done"}
           ]
  end

  # Unit (conductor#433): ObanUniqueJob keeps a reason of 400 characters whole, and cuts a longer one there.
  test "ObanUniqueJob logs the first 400 characters of a reason", %{card: card} do
    :ok = APIRequests.clock_fact()
    job = %{"command" => "start_engineer", "card" => card, "fingerprint" => "#{card}:long"}

    for length <- [400, 401] do
      expect(StartEngineer, :run, fn %Scope{}, _params ->
        {:cancel, String.duplicate("a", length)}
      end)

      ObanUniqueJob.perform(%Oban.Job{args: job})
    end

    assert {:ok, actions} = StateKeeper.actions_of(card)
    kept = "stopped: " <> String.duplicate("a", 400)
    assert Enum.map(actions, & &1.result) == [kept, kept]
  end

  # Unit (conductor#59): a StateKeeper that does not answer never fails the Command.
  test "a failed write to the log gives back the Command's result", %{card: card} do
    expect(StartEngineer, :run, fn %Scope{}, _params -> :ok end)
    expect(StateKeeper, :log_action, fn _entry -> exit({:timeout, {GenServer, :call, []}}) end)
    job = %{"command" => "start_engineer", "card" => card, "fingerprint" => "f", "reason" => "R."}
    assert ObanUniqueJob.perform(%Oban.Job{args: job}) == :ok

    expect(StartEngineer, :run, fn %Scope{}, _params -> :ok end)
    expect(StateKeeper, :log_action, fn _entry -> :error end)
    assert ObanUniqueJob.perform(%Oban.Job{args: job}) == :ok
  end

  # conductor#545, the rule "Oban puts back an orphaned job after the longest Command limit": Lifeline puts back a job
  # that a hand-over left executing only once the longest Command, the code review, cannot still run, and soon after.
  test "Lifeline's rescue time is longer than the review limit, by at most 2 minutes" do
    {minutes, :minutes} = Application.fetch_env!(:conductor, Oban)[:lifeline][:rescue_after]

    review_limit = Application.fetch_env!(:conductor, ClaudeCode)[:timeout_secs]

    assert minutes * 60 > review_limit
    assert minutes * 60 - review_limit <= 120
  end

  # Unit (conductor#545): the job keeps the result text of its run and the time of the last Clock Fact, so the job
  # queue tells a merge from a branch update after a restart.
  test "a run keeps its result text and its time in the job", %{card: card} do
    :ok = APIRequests.clock_fact()
    now = StateKeeper.now()

    for {head, result, text} <- [
          {"c1", :ok, "done"},
          {"c2", {:ok, :branch_updated}, "done: :branch_updated"}
        ] do
      expect(MergePullRequest, :run, fn %Scope{}, _params -> result end)

      {:ok, job} =
        Oban.insert(
          ObanUniqueJob.new(%{
            command: "merge_pull_request",
            card: card,
            fingerprint: head,
            head: head
          })
        )

      # The job as Oban reads it from its table, with its args as JSON.
      assert ObanUniqueJob.perform(Repo.get!(Oban.Job, job.id)) == result
      assert Repo.get!(Oban.Job, job.id).meta == %{"result" => text, "at" => now}
    end
  end

  # Unit (conductor#545): a StateKeeper that does not answer gives the run no time, and a failed write of the result
  # never fails the Command.
  test "a run with no Clock time keeps its result, and a failed write keeps the Command's result",
       %{card: card} do
    expect(MergePullRequest, :run, 2, fn %Scope{}, _params -> :ok end)
    expect(StateKeeper, :now, 2, fn -> exit({:timeout, {GenServer, :call, []}}) end)
    job = merge_job(card, "c1")
    assert ObanUniqueJob.perform(job) == :ok
    assert Repo.get!(Oban.Job, job.id).meta == %{"result" => "done", "at" => nil}

    expect(Oban.Repo, :update_all, fn _conf, _query, _opts -> raise "database is busy" end)
    job = merge_job(card, "c2")

    log =
      ExUnit.CaptureLog.capture_log(fn -> assert ObanUniqueJob.perform(job) == :ok end)

    assert log =~ "ObanUniqueJob could not keep the result of merge_pull_request of #{card}"
    assert Repo.get!(Oban.Job, job.id).meta == %{}
  end

  # A kept merge job of `card` at `head`, as Oban reads it from its table.
  defp merge_job(card, head) do
    {:ok, job} =
      Oban.insert(
        ObanUniqueJob.new(%{
          command: "merge_pull_request",
          card: card,
          fingerprint: head,
          head: head
        })
      )

    Repo.get!(Oban.Job, job.id)
  end

  # A run/2 that sends its params to the test process, tagged `tag`.
  defp record(tag) do
    fn %Scope{}, params ->
      send(self(), {tag, params})
      :ok
    end
  end
end
