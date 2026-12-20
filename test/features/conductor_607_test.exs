defmodule Conductor.Features.Conductor607Test do
  # dendral/conductor#607: the old test GitHost (test/support/adapters/git_host/fake.ex) takes no new rule, so each new
  # Gitea rule goes into the Gitea twin only (docs/decisions/20261219211001-one-gitea-stand-in.md). The first two
  # scenarios run the line of `mix precommit` that the CI step "The old test GitHost takes no new rule" runs too, in a
  # repo of a temporary folder, with the base master. The third drives the GitHost Sensor through the real Gitea Adapter
  # and the Gitea twin, in place of the old test GitHost's `fail_changed_files/2`.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the third scenario names the Gitea module as the GitHost Adapter in the app's config, and the
  # StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-607.feature"

  import Conductor.TestGit

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle.Checks.RequiredChecksReported
  alias Conductor.Inputs.Sensors.GitHost, as: GitHostSensor
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  @moduletag :tmp_dir

  @fake "test/support/adapters/git_host/fake.ex"

  @fake_text """
  defmodule Fake do
    def kept, do: :ok

    def unused, do: :ok
  end
  """

  @workflow "name: Visual landing\non:\n  pull_request:\n    paths: ['test/visual/**']\n" <>
              "jobs:\n  visual-landing:\n    runs-on: ubuntu-latest\n"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  # Scenario: A pull request adds a rule to the old test GitHost

  defgiven ~r/^an Engineer adds a function to test\/support\/adapters\/git_host\/fake.ex\z/,
           _,
           %{tmp_dir: tmp} do
    repo =
      branch(tmp, String.replace(@fake_text, "def kept", "def new_rule, do: :ok\n\n  def kept"))

    {:ok, %{repo: repo}}
  end

  defwhen ~r/^CI checks the pull request\z/, _, %{repo: repo} do
    [command | args] = check_line()
    {out, code} = System.cmd(command, args, cd: repo, stderr_to_stdout: true)
    {:ok, %{out: out, code: code}}
  end

  defthen ~r/^CI fails the pull request\z/, _, %{out: out, code: code} do
    assert code == 1, out
  end

  defthen ~r/^the message names the Gitea twin as the place for the rule\z/, _, %{out: out} do
    assert out =~ "#{@fake} takes no new line"
    assert out =~ "test/support/adapters/git_host/gitea/twin.ex"
  end

  # Scenario: A pull request deletes lines of the old test GitHost

  defgiven ~r/^an Engineer deletes a function of fake.ex that no test calls\z/, _, %{tmp_dir: tmp} do
    repo = branch(tmp, String.replace(@fake_text, "\n  def unused, do: :ok\n", ""))
    {:ok, %{repo: repo}}
  end

  defthen ~r/^CI passes that check\z/, _, %{out: out, code: code} do
    assert code == 0, out
  end

  # Scenario: A failed read of the changed files keeps every job required

  defgiven ~r/^the Gitea twin answers 500 to the read of the changed files of a pull request\z/,
           _,
           _ do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    card = Twin.add_card()
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")

    # The Poller read the Card in Build before its Engineer opened the pull request.
    :ok = BoardActions.read_column(card)
    :ok = GitHostSensor.read(card)

    # Master's CI file runs its job only on test/visual/**: the pull request changes the Makefile only, so a read of
    # its files would leave the job out.
    Twin.commit_file("conductor", ".gitea/workflows/visual-landing.yml", @workflow)
    :ok = Twin.open_pull_request(card, "c0ffee1", ["Makefile"])
    Twin.fail(card, :pull_files, 500)
    {:ok, %{card: card}}
  end

  defwhen ~r/^the StateKeeper walks the Card\z/, _, %{card: card} do
    :ok = BoardActions.read_column(card)
    assert_raise MatchError, fn -> GitHostSensor.read(card) end

    # The failed read sent no RequiredChecks Fact, so no Fact leaves out the job of visual-landing.yml.
    refute Map.has_key?(StateKeeperReads.facts(card), :required_checks)

    # The StateKeeper walks the Card with its open pull request and no Fact of its required checks.
    pull = %PullRequest{
      card: card,
      number: Twin.pull_request(card).number,
      head: "c0ffee1",
      ci_commit: "c0ffee1"
    }

    :ok = StateKeeper.update(pull)
    :ok
  end

  defthen ~r/^RequiredChecksReported keeps every job of the pull request required\z/, _, %{
    card: card
  } do
    # The walk stops at RequiredChecksReported and waits on every job: no Fact names the required jobs of the head.
    assert StateKeeperReads.walk(card).check == RequiredChecksReported
    assert StateKeeperReads.results(card)[RequiredChecksReported].result == :wait

    # The 500 came once: the next read gives the Fact, from the files of the pull request.
    :ok = GitHostSensor.read(card)
    assert %{commit: "c0ffee1", required: required} = StateKeeperReads.facts(card).required_checks
    refute "Visual landing / visual-landing (pull_request)" in required
  end

  # The words of the check: the line of `mix precommit` that names fake.ex, with no `cmd`.
  defp check_line do
    precommit = Mix.Project.config()[:aliases][:precommit]
    ["cmd" | args] = precommit |> Enum.find(&(&1 =~ @fake)) |> OptionParser.split()
    args
  end

  # A repo whose master holds `@fake_text` in fake.ex, on a branch that changes fake.ex to `text`.
  defp branch(tmp, text) do
    repo = Path.join(tmp, "repo")
    git!(tmp, ["init", "--quiet", "--initial-branch=master", repo])
    File.mkdir_p!(Path.join(repo, Path.dirname(@fake)))
    File.write!(Path.join(repo, @fake), @fake_text)
    commit!(repo, "master")
    git!(repo, ["update-ref", "refs/remotes/origin/master", "master"])
    git!(repo, ["checkout", "--quiet", "-b", "engineer/1-change"])
    File.write!(Path.join(repo, @fake), text)
    commit!(repo, "branch")
    repo
  end
end
