defmodule Conductor.Features.Conductor478Test do
  # dendral/conductor#478: each Card's end deletes its Linux user, whatever its Engineer's state and whatever its clone
  # holds. Before it, a Card whose Engineer had ended first (card-dendral-dashboard-237, card-dendral-platform-805), or
  # whose clone held an untracked folder (card-alton-atland-site-20), kept its user with its processes. Each scenario
  # runs the real Claude Code Engineer on its stand-ins (test/support/claude_code_test_setup.ex): the stand-in sudo
  # records each call, and the root helper runs in its test mode, with the homes in the temporary folder. The Card's
  # end is the `WorkEnded` Event that the StateKeeper publishes, with `engineer?` as the Engineers Sensor reads it; the
  # EventBus hands the Command it picks to ObanUniqueJob, which runs it. The property test of the rule is
  # test/laws/every_work_end_deletes_the_user_test.exs.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test GitHost is a named process, ObanUniqueJob writes to the shared sandbox, and the setup names the
  # Engineer in the app's config and changes the PATH of the whole VM.
  use Cabbage.Feature, async: false, file: "conductor-478.feature"

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Runtime.EventBus

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    System.put_env("FAKE_TMUX_QUITS", "1")
    on_exit(fn -> System.delete_env("FAKE_TMUX_QUITS") end)
    {:ok, TestSetup.setup(tmp)}
  end

  # Scenario: The Engineer runs when the Card ends

  defgiven ~r/^a Card whose Engineer runs\z/, _, %{card: card} do
    start(card)
    :ok
  end

  # Scenario: The Engineer ended before the Card

  defgiven ~r/^a Card whose Engineer session ended while the work went on\z/, _, %{card: card} do
    start(card)
    :ok = ClaudeCode.end_session(card)
    refute ClaudeCode.running?(card)
    :ok
  end

  # Scenario: The clone holds files that are not committed

  defgiven ~r/^a Card whose clone holds an untracked folder\z/, _, %{card: card, clone: clone} do
    start(card)
    # A test run of the Engineer left its cache: git shows it as `?? tests/__pycache__/`.
    cache = Path.join([clone, "tests", "__pycache__"])
    File.mkdir_p!(cache)
    File.write!(Path.join(cache, "test_site.cpython-312.pyc"), "cache")
    :ok
  end

  defwhen ~r/^the Card ends\z/, _, %{card: card, sudo_log: sudo_log} do
    File.write!(sudo_log, "")

    :ok =
      EventBus.publish(%WorkEnded{card: card, why: :closed, engineer?: ClaudeCode.running?(card)})

    Oban.drain_queue(queue: :default)
    :ok
  end

  defthen ~r/^Conductor ends the Engineer and deletes the Card's Linux user\z/, _, ctx do
    refute ClaudeCode.running?(ctx.card)
    assert File.read!(ctx.tmux_log) =~ "-l /exit"
    deleted(ctx)
  end

  defthen ~r/^Conductor deletes the Card's Linux user\z/, _, ctx do
    refute ClaudeCode.running?(ctx.card)
    deleted(ctx)
  end

  # The Card's Engineer runs as its Linux user, in its home with its clone.
  defp start(card) do
    :ok = ClaudeCode.start(card, "the first prompt")
    assert ClaudeCode.running?(card)
  end

  # The root helper deleted the Card's user, and its home with its clone is gone.
  defp deleted(%{home: home, sudo_log: sudo_log, card: card}) do
    user = "card-" <> String.replace(card, "#", "-")
    assert File.read!(sudo_log) =~ "session-user-root.sh delete #{user}\n"
    refute File.exists?(home)
    :ok
  end
end
