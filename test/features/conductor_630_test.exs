defmodule Conductor.Features.Conductor630Test do
  # dendral/conductor#630: Conductor runs the code review right after the first green CI, in BuildToReview before
  # MasterCurrent, so a failed review costs no merge-queue turn and no second CI run. The steps drive the real Gitea
  # Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), as the tests of conductor#548 and
  # conductor#590 do: one Poller pass reads the column and the pull request of the Card, gives the Board order of the
  # Build column, and runs each picked Command. The test Reviewer (test/support/fake_reviewer.ex) gives the saved answer
  # of each review.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-630.feature"

  import Ecto.Query, only: [from: 2]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # A tag in this file would be a tag of this repo, so the texts build "shortcut:" from two parts.
  @mark "short" <> "cut:"

  # A Card whose text passes SpecValid (conductor#199), with two Definition of Done lines.
  @success "- The report names the Card in its first line. Test: unit\n- The report lists each test of the Card. Test: unit"

  @diff """
  diff --git a/lib/report.ex b/lib/report.ex
  --- a/lib/report.ex
  +++ b/lib/report.ex
  @@ -1,2 +1,3 @@
   defmodule Report do
  +  def lines(card), do: [card]
   end
  """

  # A verified Fail on DOD 2: its quote is the DOD 2 line, and it names a new line of the diff.
  @fail_dod_2 """
  | Row | Result | Quote | Where | Reason |
  | --- | --- | --- | --- | --- |
  | DOD 1 | Pass | | | |
  | DOD 2 | Fail | The report lists each test of the Card. | lib/report.ex:2 | It lists the Card only. |
  | SCORE | 6 | | | The list of tests is missing. |
  """

  # The file of the newest commit, with a tag that the Card fixes.
  @tagged """
  defmodule Report do
    # #{@mark} [sc-0f9566ea] one line for each Card; the upgrade path is conductor#630
    def lines(card), do: [card]
  end
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: A green Card behind master gets its review before its branch update

  defgiven ~r/^CI passed on the newest commit of a Card's pull request\z/, _, _ do
    {:ok, %{card: green_card()}}
  end

  defgiven ~r/^the branch lacks a commit of master\z/, _, %{card: card} do
    Twin.move_master(card)
    :ok
  end

  defgiven ~r/^no code review of that commit exists\z/, _, %{card: card} do
    assert reviews(card) == []
    :ok
  end

  defwhen ~r/^Conductor walks the Card\z/, _, %{card: card} do
    tick(card)
    :ok
  end

  defthen ~r/^Conductor runs the code review of that commit\z/, _, %{card: card} do
    assert [review] = reviews(card)
    assert review =~ "<!-- code-review commit=c0ffee1 "
    assert [{_prompt, ask}] = FakeReviewer.calls(card)
    assert ask =~ "at commit c0ffee1"
    :ok
  end

  defthen ~r/^Conductor does not update the branch\z/, _, %{card: card} do
    assert %{head: "c0ffee1"} = Twin.pull_request(card)
    # The review came first: Conductor queued no update of the branch before the review.
    assert first_of(card, ["review_code", "update_branch"]) == "review_code"
    :ok
  end

  # Scenario: A failed review sends the Card back to its Engineer before any branch update

  defgiven ~r/^CI passed on the newest commit, and the branch lacks a commit of master\z/, _, _ do
    card = green_card()
    Twin.move_master(card)
    {:ok, %{card: card}}
  end

  defgiven ~r/^the code review of that commit failed with fix tries left\z/, _, %{card: card} do
    FakeReviewer.answer(card, @fail_dod_2)
    :ok
  end

  defthen ~r/^the Card shows in Build, and its Engineer gets a Fresh Start that names the review comment\z/,
          _,
          %{card: card} do
    tick(card)
    assert [review] = reviews(card)
    assert review =~ "round=1 blocking=DOD 2 verdict=fail"
    assert StateKeeperReads.stage(card) == :build
    assert [{^card, prompt}] = FakeAISession.fresh_start_prompts()
    assert prompt =~ "code-review comment of commit c0ffee1"
    # The walk stops at the failed review, so it never reaches MasterCurrent.
    assert StateKeeperReads.results(card)[MasterCurrent] == nil
    assert updates(card) == []
    :ok
  end

  # Scenario: A passed review carries over the branch update

  defgiven ~r/^the code review passed the newest commit of a Card\z/, _, _ do
    card = green_card()
    Twin.move_master(card)
    tick(card)
    assert [review] = reviews(card)
    assert review =~ "commit=c0ffee1 "
    assert review =~ "verdict=pass"
    {:ok, %{card: card}}
  end

  defgiven ~r/^Conductor updated the branch with master in the Card's merge-queue turn\z/,
           _,
           %{card: card} do
    ticks(card, 2)
    assert %{head: "update-" <> _ = update, merged: false} = Twin.pull_request(card)
    assert [_update] = updates(card)
    {:ok, %{update: update}}
  end

  defwhen ~r/^CI passes on the update commit\z/, _, %{card: card} do
    Twin.ci(card, "success")
    ticks(card, 3)
    :ok
  end

  defthen ~r/^Conductor merges the pull request with no second review\z/, _, %{
    card: card,
    update: update
  } do
    assert %{merged: true} = Twin.pull_request(card)
    assert [_pass, carried] = reviews(card)

    assert carried =~
             "Conductor's code review of commit #{update}: Pass, carried from commit c0ffee1."

    assert [_one_call] = FakeReviewer.calls(card)
    :ok
  end

  # Scenario: No review runs while a fixed shortcut tag stays

  defgiven ~r/^CI passed on the newest commit of a Card\z/, _, _ do
    {:ok, %{card: green_card("Fixes shortcuts: [sc-0f9566ea] (conductor)")}}
  end

  defgiven ~r/^the code still holds a shortcut tag that the Card fixes\z/, _, %{card: card} do
    [repo, _number] = String.split(card, "#")
    Twin.commit_tree(repo, "c0ffee1", %{"lib/report.ex" => @tagged})
    :ok
  end

  defthen ~r/^the walk stops at NoShortcuts, and Conductor runs no code review\z/, _, %{
    card: card
  } do
    ticks(card, 2)
    assert Twin.statuses(card)["conductor/NoShortcuts"] == "failure"
    assert StateKeeperReads.stage(card) == :build
    assert FakeReviewer.calls(card) == []
    assert reviews(card) == []
    assert %{merged: false} = Twin.pull_request(card)
    :ok
  end

  # A reversible Card of its own repo, moved into Build by the Owner, whose pull request at c0ffee1 passed CI. Its
  # Engineer ended its turn, so a Fresh Start types at once (conductor#274). `line`, when given, goes into its text and
  # names its repo for `conductor`.
  defp green_card(line \\ nil) do
    repo = "review-first-#{System.unique_integer([:positive])}"
    card = Twin.add_card(repo)

    now_we_can =
      "The report lists the tests." <>
        if(line, do: "\n\n" <> String.replace(line, "(conductor)", "(#{repo})"), else: "")

    Twin.write_card(
      card,
      CardText.valid(put: %{"Now We Can" => now_we_can, "Success Criteria" => @success})
    )

    Twin.move(card, "Build")
    tick(card)
    HookPass.send(card, "Stop", DateTime.utc_now(), %{})
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "success")
    card
  end

  defp reviews(card), do: Enum.filter(Twin.comments(card), &(&1 =~ "<!-- code-review "))

  # The update_branch jobs of `card`.
  defp updates(card), do: jobs(card, ["update_branch"])

  # The first Command of `commands` that Conductor queued for `card`, or nil.
  defp first_of(card, commands) do
    case jobs(card, commands) do
      [first | _rest] -> first.args["command"]
      [] -> nil
    end
  end

  defp jobs(card, commands),
    do:
      Repo.all(
        from(job in Oban.Job,
          where: fragment("json_extract(?, '$.card')", job.args) == ^card,
          where: fragment("json_extract(?, '$.command')", job.args) in ^commands,
          order_by: job.id
        )
      )

  defp ticks(card, n), do: for(_n <- 1..n, do: tick(card))

  # One Poller pass for one Card: each Sensor reads it, the board reconcile gives the Board order of the Build column,
  # and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    {:ok, column} = Gitea.column(card)
    :ok = StateKeeper.update(%Column{card: card, column: column})
    :ok = Sensors.GitHost.read(card)
    :ok = StateKeeper.update(%BuildOrder{order: [card]})
    Oban.drain_queue(queue: :default)
    :ok
  end
end
