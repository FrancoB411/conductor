defmodule Conductor.Features.Conductor34Test do
  # dendral/conductor#34: every prompt that Conductor sends lives in one folder, one file for each prompt
  # (docs/decisions/0008-prompts-in-one-folder.md).
  # The first scenario runs the real Claude Code Engineer and its stand-ins (test/support/claude_code_test_setup.ex). The
  # stand-in tmux records each call, so the Then reads the claude command from its log.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the Engineer and the prompt folder in the app's config, puts the stand-ins first on the
  # PATH of the whole VM, and the StateKeeper and the test GitHost are named processes.
  use Cabbage.Feature, async: false, file: "conductor-34.feature"

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Prompts
  alias Conductor.PromptSlots
  alias Conductor.PromptText

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    {:ok, TestSetup.setup(tmp)}
  end

  # Scenario: The Engineer gets its first prompt from the prompt file

  # The step copies the prompt folder and changes the copy of first.md only, then points Conductor at the copy: so the
  # Then proves that a change to the file alone reaches the next Engineer, with no change in lib/.
  defgiven ~r/^the file priv\/prompts\/engineer\/first.md\z/, _, %{tmp_dir: tmp} do
    assert File.regular?("priv/prompts/engineer/first.md")
    prompts = Path.join(tmp, "prompts")
    File.cp_r!("priv/prompts", prompts)
    first = Path.join(prompts, "engineer/first.md")

    File.write!(
      first,
      String.trim_trailing(File.read!(first)) <> " The Owner changed this sentence.\n"
    )

    config = Application.get_env(:conductor, Prompts)
    Application.put_env(:conductor, Prompts, folder: prompts)

    on_exit(fn ->
      if config,
        do: Application.put_env(:conductor, Prompts, config),
        else: Application.delete_env(:conductor, Prompts)
    end)

    {:ok, %{first: first}}
  end

  defwhen ~r/^Conductor starts the Engineer of a Card\z/, _, %{card: card} do
    assert AISession.start(card, [], nil) == :ok
    :ok
  end

  defthen ~r/^the Engineer's first prompt is the text of that file, with the Card filled in\z/,
          _,
          %{card: card, first: first, tmux_log: log} do
    [_repo, number] = String.split(card, "#")

    prompt =
      first
      |> File.read!()
      |> String.trim()
      |> String.replace("{{card}}", card)
      |> String.replace("{{number}}", number)

    session = "card-" <> String.replace(card, "#", "-")

    # The stand-in tmux logs its arguments joined by spaces, and the prompt is the last argument of claude, after the
    # flags of its `conductor` MCP server (conductor#341).
    flags = "claude --name #{session} --remote-control #{session} --mcp-config="

    assert File.read!(log) =~
             ~r/#{Regex.escape(flags)}\S+ --allowedTools=mcp__conductor #{Regex.escape(prompt)}\n/

    :ok
  end

  # Scenario: A prompt with an unknown slot fails the tests

  defgiven ~r/^a prompt file with a slot that the prompt module does not know\z/, _, %{
    tmp_dir: tmp
  } do
    prompts = Path.join(tmp, "prompts")
    File.cp_r!("priv/prompts", prompts)
    File.mkdir_p!(Path.join(prompts, "reviewer"))

    File.write!(
      Path.join(prompts, "reviewer/first.md"),
      "Review the pull request {{pull_request}} of {{card}}.\n"
    )

    {:ok, %{check: fn -> PromptSlots.check(prompts) end}}
  end

  # Scenario: Prompt text in the code fails the tests

  defgiven ~r/^a module in lib\/ that holds the text of a prompt\z/, _, %{tmp_dir: tmp} do
    lib = Path.join(tmp, "lib")
    File.cp_r!("lib", lib)

    File.write!(Path.join(lib, "conductor/greeter.ex"), """
    defmodule Conductor.Greeter do
      def prompt(card),
        do: "You are the Engineer of Card \#{card}. Read the Card in full, read AGENTS.md, and build the Card test first."
    end
    """)

    {:ok, %{check: fn -> PromptText.check(lib, "priv/prompts") end}}
  end

  # Both scenarios: the check that the Given set up is the check that a unit test runs on the repo.

  defwhen ~r/^the tests run\z/, _, %{check: check} do
    {:ok, %{result: check.()}}
  end

  defthen ~r/^they fail and name the file and the slot\z/, _, %{result: result} do
    assert {:error, message} = result
    assert message =~ "reviewer/first.md"
    assert message =~ "{{pull_request}}"
    refute message =~ "{{card}}"
    :ok
  end

  defthen ~r/^they fail and name the module\z/, _, %{result: result} do
    assert {:error, message} = result
    assert message =~ "Conductor.Greeter"
    refute message =~ "Conductor.Adapters"
    :ok
  end
end
