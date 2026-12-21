defmodule Conductor.Features.Conductor615Test do
  # dendral/conductor#615 is the Contract Card of conductor#537. A migration drops the table merge_times. Since
  # conductor#537, no code of lib/ reads or writes the table. The merge budget reads each green and merge time from
  # Gitea (guides/architecture/changing-code.md, "When Conductor Needs Two Cards").
  # The first scenario runs the real migrations on a new SQLite file in a tmp folder, through a dynamic Repo. The test
  # conductor_530_test.exs does the same. Then the scenario restarts the StateKeeper on the shared test database, which
  # holds every migration. It drives the merge budget through the Gitea twin, as conductor_537_test.exs does. The twin
  # lives in test/support/adapters/git_host/gitea/twin.ex.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-615.feature"

  import Conductor.MergeBudgetSteps, only: [merge_not_run: 1, restart: 0]
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Migrations
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.ShortcutTags
  alias Conductor.Test.CardText

  @moduletag :tmp_dir

  # The migration of this Card, which drops the table.
  @dropped 20_261_220_175_349

  # The id of the shortcut tag of conductor#537 that marked the table.
  @tag_id "sc-537a1f0d"

  # Sat 2026-12-19, in UTC.
  @day ~U[2026-12-19 00:00:00Z]

  # Each merge of the history waits 15 minutes from its green CI, so the merge budget is 15 minutes.
  @wait 15 * 60

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    [repo: Migrations.start_repo(tags.tmp_dir), migrations: Migrations.all()]
  end

  defp migrate(%{repo: repo, migrations: migrations}, direction, opts),
    do: Migrations.run(repo, migrations, direction, opts)

  # Scenario: The migration drops the table

  defgiven ~r/^a database with the merge_times table and the code of card conductor#537\z/,
           _,
           %{repo: repo} = context do
    # The test runs each migration before this Card, so the old migration that made the table runs before the drop.
    # Then it saves one row, as the StateKeeper before conductor#537 wrote it.
    migrate(context, :up, to: @dropped - 1)
    assert Migrations.table?(repo, "merge_times")

    Migrations.query!(
      repo,
      "insert into merge_times (card, build_at) values ('conductor#1', '2026-12-18T10:00:00Z')"
    )

    # The code of conductor#537 names the table nowhere in lib/.
    assert for(
             file <- Path.wildcard("lib/**/*.{ex,exs,heex}"),
             File.read!(file) =~ "merge_times",
             do: file
           ) ==
             []

    :ok
  end

  defwhen ~r/^the standby runs the migrations\z/, _, context do
    assert @dropped in migrate(context, :up, all: true)
    :ok
  end

  defthen ~r/^the database has no merge_times table, and Conductor starts and computes the merge budget from Gitea\z/,
          _,
          %{repo: repo} do
    refute Migrations.table?(repo, "merge_times")

    # The shared test database holds every migration too, so it has no table either.
    assert Repo.query!("select name from sqlite_master where name = 'merge_times'").rows == []

    # 20 merges, each 15 minutes after its green CI. Conductor starts, and the Measures Sensor reads them from Gitea.
    for hour <- 0..19, do: Twin.merged_after_green(at(hour, 0), @wait)
    restart()
    MeasuresPass.run(at(20, 30))

    # A Card in Review turns green at 21:00. Its wait to merge ends after the budget of 15 minutes, from Gitea's time.
    card = in_review(at(21, 0))
    StopsPass.run(DateTime.add(at(21, 0), @wait + 60))
    assert [%Stop{began_at: began}] = merge_not_run(card)
    assert began == DateTime.add(at(21, 0), @wait)
    :ok
  end

  # Scenario: The shortcut is gone

  defgiven ~r/^the merge of this Card\z/, _, _ do
    {files, 0} = System.cmd("git", ["ls-files"])

    {:ok,
     %{
       files:
         for(
           path <- String.split(files, "\n", trim: true),
           File.regular?(path),
           do: {path, File.read!(path)}
         )
     }}
  end

  defwhen ~r/^the NoShortcuts Check searches the repo for the shortcut tag that card conductor#537 adds for merge_times\z/,
          _,
          %{files: files} do
    # The FindShortcuts Command of the NoShortcuts Check reads the tags of the files by `ShortcutTags.tags_in/1`.
    {:ok, %{tags: ShortcutTags.tags_in(files)}}
  end

  defthen ~r/^it finds no tag\z/, _, %{tags: tags} do
    assert tags != [], "the search reads the tags of the repo"
    assert for(%{id: @tag_id} = tag <- tags, do: tag) == []
    assert {1, _no_tag} = ShortcutTags.card(File.cwd!(), "conductor#615")
    :ok
  end

  # A Card in Review passed the code review of its newest commit, in Build (conductor#630): the marker of a passed
  # review, as Conductor writes it on the Card (conductor#165).
  @passed "A saved review.\n\n<!-- code-review commit=c0ffee1 inputs=v1:x round=1 blocking= verdict=pass -->"

  # A Card in Review whose CI turned green at `green_at`, which the GitHost Sensor reads at that time.
  defp in_review(green_at) do
    card = Twin.green_in_review(CardText.valid(), green_at)
    :ok = Gitea.add_comment(card, @passed)
    :ok = Sensors.GitHost.read(card)
    :ok = BoardActions.read_column(card)
    CommandJobs.cancel(card, "merge_pull_request")
    Oban.drain_queue(queue: :default)
    StopsPass.run(green_at)
    card
  end

  defp at(hour, minute), do: DateTime.add(@day, hour * 3600 + minute * 60)
end
