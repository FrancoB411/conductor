defmodule Conductor.Adapters.AISession.ClaudeCodePromptSuggestionsTest do
  # The end-to-end check of conductor#223 against the real Claude Code: an Engineer session that Conductor started holds
  # no suggested prompt in its input box after a turn. The stand-in claude of the other tests
  # (test/fixtures/shell/claude) copies a belief about the setting promptSuggestionEnabled; this test checks that
  # belief on the claude of PATH.
  #
  # CI has no claude and no login, so `mix test` leaves this test out (test/test_helper.exs). Run it by hand on the
  # workstation: `mix test --only real_claude`. It sends up to ten short prompts with the login of the user.
  #
  # The test makes a temporary HOME that holds a copy of the login of the user, and a temporary origin repo.
  # ClaudeCode.start/2, the real start of an Engineer, starts two Engineers in a tmux server of their own. Claude Code
  # 2.1.316 suggests a prompt (such as "run hello.py") after some turns that change a file, not after each one. So
  # each prompt changes a file, and both Engineers take the same turns, as the TechLead types them.
  #   1. Control: the test removes promptSuggestionEnabled from the session settings of conductor#2 after the start.
  #      Claude Code reads that file again when it changes. The turns go on until its input box shows a suggestion.
  #      If none shows after the last turn, the test cannot see a suggestion, and it fails.
  #   2. Check: conductor#1 keeps the settings that Conductor writes. After each turn, its input box must be empty: the
  #      line `❯` alone.
  # Not async: the test changes the app's config and the TMUX values of the whole VM.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.AISession.ClaudeCode

  @moduletag :real_claude
  @moduletag :tmp_dir
  @moduletag timeout: :timer.minutes(20)

  @engineer "card-conductor-1"
  @control "card-conductor-2"
  @prompts [
    "Create the file hello.py that prints hello. Then say in one sentence what you did.",
    "Add a line to hello.py that prints bye. Then say in one sentence what you did.",
    "Create the file add.py with a function add(a, b). Then say in one sentence what you did.",
    "Add a docstring to add in add.py. Then say in one sentence what you did.",
    "Create the file test_add.py that tests add with pytest. Then say in one sentence what you did."
  ]

  setup %{tmp_dir: tmp} do
    for tool <- ~w(claude tmux), do: assert(System.find_executable(tool), "no #{tool} on PATH")
    login = Path.expand("~/.claude/.credentials.json")
    assert File.exists?(login), "no login of Claude Code at #{login}"

    home = Path.join(tmp, "home")
    File.mkdir_p!(Path.join(home, ".claude"))
    File.cp!(login, Path.join(home, ".claude/.credentials.json"))

    # The values that a user who finished the onboarding has, so the theme screen does not show first.
    File.write!(
      Path.join(home, ".claude.json"),
      ~s({"theme": "dark", "hasCompletedOnboarding": true})
    )

    origin = Path.join(tmp, "origin")
    seed_origin(origin, Path.join(tmp, "seed"))
    own_tmux_server(home)

    use_claude_code(
      folder: Path.join(tmp, "engineers"),
      repo_base: origin,
      claude_settings: Path.join(home, ".claude.json")
    )

    %{folder: Path.join(tmp, "engineers")}
  end

  test "the input box of an Engineer that Conductor started is empty after a turn (conductor#223)",
       %{folder: folder} do
    IO.puts("claude #{elem(System.cmd("claude", ["--version"]), 0)}")
    [first | next] = @prompts
    assert ClaudeCode.start("conductor#1", first) == :ok
    assert ClaudeCode.start("conductor#2", first) == :ok

    control = Path.join(folder, "conductor-2/.claude/settings.local.json")

    File.write!(
      control,
      control
      |> File.read!()
      |> Jason.decode!()
      |> Map.delete("promptSuggestionEnabled")
      |> Jason.encode!()
    )

    suggestion = take_turns(1, next)
    IO.puts("control: with promptSuggestionEnabled removed, the input box holds: #{suggestion}")
  end

  # Waits for the end of turn `turn` in both sessions, and checks that the Engineer's input box is empty. It returns
  # the control's input line once it holds a suggestion, and else types the next prompt into both sessions.
  defp take_turns(turn, next) do
    for session <- [@engineer, @control], do: wait_turns(session, turn)

    shown = tmux!(["capture-pane", "-p", "-t", @engineer])

    assert input_line(shown) == "❯",
           "turn #{turn}: the input box of the Engineer that Conductor started holds a suggestion:\n#{shown}"

    shown = tmux!(["capture-pane", "-p", "-t", @control])

    case {input_line(shown), next} do
      {"❯", []} ->
        flunk(
          "control: claude suggested no prompt with the key removed; the test cannot see one:\n#{shown}"
        )

      {"❯", [prompt | rest]} ->
        Enum.each([@engineer, @control], &type(&1, prompt))
        take_turns(turn + 1, rest)

      {suggestion, _rest} ->
        suggestion
    end
  end

  defp seed_origin(origin, seed) do
    git!(["init", "--quiet", "--bare", Path.join(origin, "conductor.git")])
    git!(["clone", "--quiet", Path.join(origin, "conductor.git"), seed])

    git!([
      "-C",
      seed,
      "-c",
      "user.name=check",
      "-c",
      "user.email=check@localhost",
      "commit",
      "--quiet",
      "--allow-empty",
      "-m",
      "start"
    ])

    git!(["-C", seed, "push", "--quiet", "origin", "HEAD"])
  end

  # A tmux server of its own, in its own socket folder: ClaudeCode runs the plain `tmux`, and the sessions of the real
  # Engineers stay out of reach. The server holds HOME for each session that it runs, so claude reads the temporary
  # home and not the user's.
  # The socket folder is short, not in the test's tmp_dir: a socket path has at most 107 bytes.
  defp own_tmux_server(home) do
    socket_folder =
      Path.join(System.tmp_dir!(), "conductor-223-#{System.unique_integer([:positive])}")

    File.mkdir_p!(socket_folder)
    on_exit(fn -> File.rm_rf(socket_folder) end)
    saved = for name <- ~w(TMUX TMUX_TMPDIR), do: {name, System.get_env(name)}
    System.delete_env("TMUX")
    System.put_env("TMUX_TMPDIR", socket_folder)

    on_exit(fn ->
      kill_server(socket_folder)
      Enum.each(saved, &restore_env/1)
    end)

    unset = for name <- ~w(ANTHROPIC_API_KEY CLAUDECODE CLAUDE_CODE_ENTRYPOINT), do: {name, nil}

    {_out, 0} =
      System.cmd("tmux", ~w(-f /dev/null new-session -d -s hold), env: [{"HOME", home} | unset])
  end

  defp kill_server(socket_folder) do
    env = [{"TMUX_TMPDIR", socket_folder}, {"TMUX", nil}]
    _done = System.cmd("tmux", ["kill-server"], env: env, stderr_to_stdout: true)
    :ok
  end

  defp restore_env({name, nil}), do: System.delete_env(name)
  defp restore_env({name, value}), do: System.put_env(name, value)

  # ClaudeCode with `settings` over its config, as the app's config of production has it, back after the test.
  defp use_claude_code(settings) do
    config = Application.fetch_env!(:conductor, ClaudeCode)
    on_exit(fn -> Application.put_env(:conductor, ClaudeCode, config) end)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.merge(config, [keys_pause: 500] ++ settings)
    )
  end

  # Waits until the session ended `turns` turns, and Claude Code had time to suggest a prompt. It counts the line
  # "✻ <verb> for <n>s" that Claude Code shows at the end of each turn, in the whole history of the pane. The test polls
  # the screen of a program outside the VM, so no message tells it when a turn ends.
  defp wait_turns(session, turns, tries \\ 120)

  defp wait_turns(session, turns, 0) do
    flunk(
      "#{session} did not end turn #{turns} in 4 minutes. Its screen:\n#{tmux!(["capture-pane", "-p", "-t", session])}"
    )
  end

  defp wait_turns(session, turns, tries) do
    ended =
      Regex.scan(~r/^✻ .* for \d+s/mu, tmux!(["capture-pane", "-p", "-S", "-", "-t", session]))

    if length(ended) >= turns do
      Process.sleep(20_000)
    else
      Process.sleep(2_000)
      wait_turns(session, turns, tries - 1)
    end
  end

  # The input line: the last line that starts with the prompt sign, with its trailing spaces cut. Claude Code pads the
  # line with no-break spaces.
  defp input_line(shown) do
    shown
    |> String.split("\n")
    |> Enum.filter(&String.starts_with?(&1, "❯"))
    |> List.last("")
    |> String.replace(" ", " ")
    |> String.trim_trailing()
  end

  defp type(session, prompt) do
    tmux!(["send-keys", "-t", session, "-l", prompt])
    tmux!(["send-keys", "-t", session, "Enter"])
  end

  defp tmux!(args) do
    {out, 0} = System.cmd("tmux", args)
    out
  end

  defp git!(args) do
    {_out, 0} = System.cmd("git", args, stderr_to_stdout: true)
    :ok
  end
end
