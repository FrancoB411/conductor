defmodule Conductor.Features.Conductor79Test do
  # dendral/conductor#79: ObanUniqueJob runs only the new form of the move Card Command. A migration cancels each
  # move job kept in the old form, and removes the saved column of its Card, so the StateKeeper publishes the Card's
  # Event again on the next Column Fact and the CommandPicker picks the move again in the new form
  # (docs/decisions/0027-cancel-old-form-moves-at-deploy.md).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps restart the named StateKeeper, and ObanUniqueJob writes to the shared sandbox.
  use Cabbage.Feature, async: false, file: "conductor-79.feature"
  use Mimic

  import Ecto.Query, only: [from: 2]

  alias Conductor.Commands.MoveCard
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.FailedCommits
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.Migrations
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Test.CardText
  alias Ecto.Migrator

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, card: "conductor##{System.unique_integer([:positive])}"}
  end

  # Scenario: Leftover old-format move jobs are cancelled

  defgiven ~r/^a "move Card" job in the old format that has not run\z/, _, %{card: card} do
    # Before the deploy: the Card is in Build, its pull request is green, so its Stage is Review. ObanUniqueJob kept
    # the move to Review in the old form, with the column only in the fingerprint. CI failed on an earlier commit of
    # the pull request, so the Card has FailedCommits too, which the GitHost reads from Gitea (conductor#544).
    pull_request = %PullRequest{
      card: card,
      number: 7,
      head: "c0ffee1",
      ci: "success",
      ci_commit: "c0ffee1",
      failed: ["bad0001"]
    }

    failed = %FailedCommits{number: 7, heads: ["bad0001"]}

    # Its text passes SpecValid (conductor#199), and the repo requires no check (conductor#408). The Sensors read
    # each Fact after the deploy: Conductor keeps no saved copy (conductor#545).
    text = %Card{card: card, body: CardText.valid()}

    # The code review passed the green commit, as a Card that goes to Review has one (conductor#630); the GitHost
    # Sensor reads it before the pull request.
    review = %CodeReview{card: card, commit: "c0ffee1", round: 1, verdict: "pass"}
    facts = [text, %RequiredChecks{card: card, commit: "c0ffee1"}, review]

    old =
      Oban.insert!(
        ObanUniqueJob.new(%{command: :move_card, card: card, fingerprint: "#{card}:review"})
      )

    # A move of another Card, kept in the new form: the deploy leaves it alone.
    other = "#{card}-other"
    new = %{command: :move_card, card: other, fingerprint: "#{other}:done", column: "Done"}
    kept = Oban.insert!(ObanUniqueJob.new(new))

    {:ok, %{pull_request: pull_request, facts: facts, failed: failed, old: old, kept: kept}}
  end

  defwhen ~r/^this Card deploys\z/, _, %{card: card, pull_request: pull_request, facts: facts} do
    # The start of the deploy runs the new migration, then starts the StateKeeper, which holds no Card. The database
    # of that deploy held the card_states table, which conductor#546 drops later, so the test makes it again first.
    migrate("add_card_states")
    migrate("cancel_old_form_moves")
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

    # The Sensors read the Card again, with the same Facts as before the deploy, in the order of Board.read_all/0: the
    # text first, then the pull request, then the column.
    for fact <- facts, do: :ok = StateKeeper.update(fact)
    :ok = StateKeeper.update(pull_request)
    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    :ok
  end

  defthen ~r/^Conductor cancels that job\z/, _, %{
    card: card,
    failed: failed,
    old: old,
    kept: kept
  } do
    assert Repo.get!(Oban.Job, old.id).state == "cancelled"
    assert Repo.get!(Oban.Job, kept.id).state == "available"

    # The cancel keeps the Card's other Facts: its FailedCommits survive, so no FreshStart comes late.
    assert Conductor.StateKeeperReads.facts(card).failed_commits == failed
    :ok
  end

  defthen ~r/^if the move is still needed, the CommandPicker queues it again in the new format\z/,
          _,
          %{card: card, old: old} do
    jobs =
      from(job in Oban.Job, where: job.state == "available" and job.id != ^old.id)
      |> Repo.all()
      # The walk of the Card in Review also picks other Commands, such as its merge; this scenario is about the move.
      |> Enum.filter(&(&1.args["card"] == card and &1.args["command"] == "move_card"))

    assert [job] = jobs

    # The new format carries the Reason of the move too (conductor#59).
    assert Map.delete(job.args, "reason") == %{
             "command" => "move_card",
             "card" => card,
             "fingerprint" => "#{card}:review",
             "column" => "Review"
           }

    assert job.args["reason"] =~ "Moved from Build to Review"

    :ok
  end

  # Scenario: The old form leaves the code

  defgiven ~r/^this Card's pull request\z/, _, _ do
    {:ok, %{files: tracked_files()}}
  end

  defwhen ~r/^the Engineer removes the old-form clause and the count\z/, _, _ do
    # The count of old-form moves is gone from the StateKeeper.
    Code.ensure_loaded!(StateKeeper)
    refute function_exported?(StateKeeper, :old_form_moves, 0)
    :ok
  end

  defthen ~r/^no `shortcut:` tag names this Card, and every move Card test passes with the new form only\z/,
          _,
          %{files: files, card: card} do
    # Built in two parts, so this file does not name the Card in a tag itself.
    tag = ~r/shortcut:.*conductor#{"#"}79\b/

    assert Enum.filter(files, &(File.read!(&1) =~ tag)) == []

    # The new form moves the Card into the column it carries. The old form gets no column from its fingerprint: no
    # code reads it any more. The unit test of ObanUniqueJob moves the Card into each of the four columns.
    stub(MoveCard, :run, fn _scope, params -> send(self(), {:moved, params}) end)
    old_form = %{"command" => "move_card", "card" => card, "fingerprint" => "#{card}:review"}
    new_form = Map.put(old_form, "column", "Review")

    ObanUniqueJob.perform(%Oban.Job{args: new_form})
    assert_received {:moved, %{card: ^card, column: "Review"}}

    ObanUniqueJob.perform(%Oban.Job{args: old_form})
    refute_received {:moved, %{column: _column}}
    :ok
  end

  # Runs the migration whose file name ends in `name` with a version of its own, inside the test's sandbox: the test
  # database already holds the migration at its own version.
  defp migrate(name) do
    module = Migrations.named(name)
    :ok = Migrator.up(Repo, System.unique_integer([:positive]), module, log: false)
  end

  # Every file git tracks, but the decision log: its old records stay as written, and one quotes the tag.
  defp tracked_files do
    {out, 0} = System.cmd("git", ["ls-files"])

    out
    |> String.split("\n", trim: true)
    |> Enum.reject(&String.starts_with?(&1, "docs/decisions/"))
    |> Enum.filter(&File.regular?/1)
  end
end
