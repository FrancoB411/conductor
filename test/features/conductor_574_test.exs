defmodule Conductor.Features.Conductor574Test do
  # dendral/conductor#574: each fix Command's fingerprint is the Fingerprinter's hash of the Command's name and its
  # params, so a fix Command runs once for each input, and every input is in its key. The first scenario holds the Facts
  # of card conductor#557, whose pull request sat green and behind master for about 8 hours: Gitea reported
  # `mergeable:false` for a moment, NoConflicts' fix updated the branch at head H, the update changed nothing, and the
  # key of that head then dropped each later update.
  # Each step gives the real StateKeeper the Facts that the GitHost Sensor reads, so the test sets each flicker of
  # Gitea exactly; the merge queue picks at each `BuildOrder` Fact, as the board reconcile gives it. The Commands run
  # through the real Gitea Adapter on the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), which holds the
  # conflict of the second scenario.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-574.feature"

  import Ecto.Query, only: [from: 2]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.NoConflicts
  alias Conductor.FakeAISession
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # The newest commit of the Card's pull request, and two commits of master: those of card conductor#557.
  @head "34af8445"
  @m1 "5cdb0c65"
  @m2 "d8074a4c"

  # Gitea's words for a branch that it cannot update from master (test/cassettes/gitea_update_branch_conflict.json).
  @conflict "merge failed because of conflict"

  # Sat 2026-12-19, 1:04 AM EST, in Unix seconds: the time of the TechLead's request to run MasterCurrent again.
  @again "1766124240"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    card = Twin.add_card("conductor-574-#{System.unique_integer([:positive])}")
    Twin.open_pull_request(card, @head, ["lib/report.ex"])
    # The Card's Engineer runs, so a conflict goes to it.
    FakeAISession.start(card, "first prompt")
    {:ok, %{card: card}}
  end

  # Scenario: An update that changed nothing, then master moves

  defgiven ~r/^a Card in Build with green CI on head H, whose branch has master M1\z/,
           _,
           %{card: card} do
    green(card)
    pull_request(card, behind: nil, mergeable: true)
    :ok
  end

  defgiven ~r/^Gitea reported mergeable false for a moment, so Conductor ran update_branch on H, which changed nothing\z/,
           _,
           %{card: card} do
    pull_request(card, behind: nil, mergeable: false)
    assert StateKeeperReads.walk(card).check == NoConflicts
    assert [%{"head" => @head}] = updates(card)

    # Gitea checked the commit: the branch held master M1 all along, so the head stays H.
    pull_request(card, behind: nil, mergeable: true)
    :ok
  end

  defwhen ~r/^master moves to M2, and the merge queue gives the Card its turn\z/,
          _,
          %{card: card} do
    pull_request(card, behind: @m2, mergeable: true)
    assert StateKeeperReads.walk(card).check == MasterCurrent
    turn(card)
    :ok
  end

  defthen ~r/^Conductor runs update_branch on H for master M2\z/, _, %{card: card} do
    assert [%{"head" => @head, "master" => @m2}] = updates(card, @m2)
    assert length(updates(card)) == 2
    :ok
  end

  # Scenario: A real conflict after an update that changed nothing

  defgiven ~r/^Conductor ran update_branch on H for master M1, which changed nothing\z/,
           _,
           %{card: card} do
    green(card)
    pull_request(card, behind: @m1, mergeable: true)
    turn(card)
    assert [%{"head" => @head, "master" => @m1}] = updates(card)
    :ok
  end

  defwhen ~r/^master moves to M2, and Gitea reports a conflict\z/, _, %{card: card} do
    Twin.move_master(card)
    Twin.conflict(card)
    pull_request(card, behind: @m2, mergeable: false)
    assert StateKeeperReads.walk(card).check == NoConflicts
    :ok
  end

  defthen ~r/^Conductor runs update_branch on H for master M2, and the Engineer gets the conflict\z/,
          _,
          %{card: card} do
    assert [%{"head" => @head, "master" => @m2}] = updates(card, @m2)

    run(card, @m2)

    assert Enum.any?(FakeAISession.notices(), fn {to, text} ->
             to == card and text =~ @conflict
           end)

    :ok
  end

  # Scenario: The same input runs once
  # Scenario: A request to run the Check again still runs the fix once more

  defgiven ~r/^Conductor ran update_branch on H for master M2\z/, _, %{card: card} do
    green(card)
    pull_request(card, behind: @m2, mergeable: true)
    turn(card)
    assert [%{"head" => @head, "master" => @m2}] = updates(card)
    :ok
  end

  defwhen ~r/^the merge queue gives the Card its turn again, with H and M2\z/, _, %{card: card} do
    turn(card)
    :ok
  end

  defthen ~r/^ObanUniqueJob drops the repeat\z/, _, %{card: card} do
    assert [_update] = updates(card)
    :ok
  end

  defwhen ~r/^the TechLead runs MasterCurrent again\z/, _, %{card: card} do
    :ok = StateKeeper.update(%RunAgain{card: card, check: MasterCurrent, at: @again})
  end

  defthen ~r/^Conductor runs update_branch on H once more\z/, _, %{card: card} do
    assert [plain, again] = Enum.sort_by(updates(card), &(&1["again"] != nil))
    assert %{"head" => @head, "master" => @m2} = plain
    assert %{"head" => @head, "master" => @m2, "again" => @again} = again
    assert String.ends_with?(again["fingerprint"], ":again-" <> @again)
    :ok
  end

  # The Facts of a Card in Build whose text passes SpecValid (conductor#199), with the required checks of its commit,
  # as the GitHost Sensor gives them before the pull request (conductor#408), and a passed code review of H: the review
  # runs before the branch update (conductor#630).
  defp green(card) do
    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    :ok = StateKeeper.update(%Card{card: card, body: CardText.valid()})
    :ok = StateKeeper.update(%CodeReview{card: card, commit: @head, round: 1, verdict: "pass"})
    :ok = StateKeeper.update(%RequiredChecks{card: card, commit: @head})
  end

  # The pull request of `card` at head H with green CI, as the GitHost Sensor reads it.
  defp pull_request(card, behind: behind, mergeable: mergeable),
    do:
      :ok =
        StateKeeper.update(%PullRequest{
          card: card,
          number: 1,
          head: @head,
          ci: "success",
          ci_commit: @head,
          behind: behind,
          mergeable: mergeable
        })

  # The board reconcile with `card` alone in the Build column: the merge queue gives the Card its turn.
  defp turn(card), do: :ok = StateKeeper.update(%BuildOrder{order: [card]})

  # Runs the kept update_branch of `card` for master `master`, as ObanUniqueJob does.
  defp run(card, master) do
    [job] = jobs(card, master)
    ObanUniqueJob.perform(job)
  end

  # The args of each update_branch job of `card`; with `master`, only those for that master commit.
  defp updates(card, master \\ nil), do: for(job <- jobs(card, master), do: job.args)

  defp jobs(card, master) do
    query =
      from(job in Oban.Job,
        where: fragment("json_extract(?, '$.card')", job.args) == ^card,
        where: fragment("json_extract(?, '$.command')", job.args) == "update_branch",
        order_by: job.id
      )

    query =
      if master,
        do:
          from(job in query, where: fragment("json_extract(?, '$.master')", job.args) == ^master),
        else: query

    Repo.all(query)
  end
end
