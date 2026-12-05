defmodule Conductor.Features.Conductor99Test do
  # dendral/conductor#99: each repo of the Board names its own locked files in config. config/test.exs gives the repo
  # `own-list` the list `X.md`; every other repo uses the app template's list (config/config.exs). The steps drive the
  # real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-99.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors
  alias Conductor.StateKeeperReads

  # The Card's text: a Story that names no file.
  # A Card whose text passes SpecValid (conductor#199).
  @text """
  ### Now We Can
  The Owner reads the rule in the guide.

  ### Why It Matters
  The guide holds the rules.

  ### Story
  ```gherkin
  Feature: The Owner reads the guide
    Scenario: The guide names the rule
      Given the guide
      When the Owner reads it
      Then the Owner sees the rule
  ```

  ### Success Criteria
  - Given the guide, when the Owner reads it, then the Owner sees the rule.

  ### Implementation Plan
  - The guide.

  ### Out of Scope
  - Nothing.
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(Conductor.FakeEngineer)
    :ok
  end

  # Scenario: A repo with its own list

  defgiven ~r/^the config gives repo A the locked file "X.md"\z/, _, _ do
    assert Application.fetch_env!(:conductor, Conductor.Core.Approval)[:locked_files]["own-list"] ==
             ["X.md"]

    {:ok, %{repo: "own-list"}}
  end

  # Scenario: A repo with no list uses the app template's list

  defgiven ~r/^the config gives repo B no list\z/, _, _ do
    # A repo of its own for each run, since the StateKeeper keeps the Cards of every test by name.
    repo = "no-list-#{System.unique_integer([:positive])}"

    refute Map.has_key?(
             Application.fetch_env!(:conductor, Conductor.Core.Approval)[:locked_files],
             repo
           )

    {:ok, %{repo: repo}}
  end

  defwhen ~r/^a Card of repo [AB] changes "(?<file>[^"]+)" after the Owner's move\z/,
          %{file: file},
          %{repo: repo} do
    card = Twin.add_card(repo)
    Twin.write_card(card, @text)
    Twin.move(card, "Build")
    tick(card)
    assert StateKeeperReads.stage(card) == :build

    Twin.open_pull_request(card, "c0ffee1", [file, "lib/conductor.ex"])
    tick(card)
    {:ok, %{card: card, changed: file}}
  end

  defthen ~r/^Conductor writes the change comment of conductor#84\z/, _, %{
    card: card,
    changed: file
  } do
    assert [comment] = Twin.comments(card)
    assert comment =~ "<!-- approved-input-changed input=locked_file -->"

    assert comment =~
             "changes the locked file `#{file}`, which the Card did not name at the move."
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end
