defmodule Conductor.Adapters.Engineer.ClaudeCode do
  @moduledoc """
  The Engineer module of Claude Code (guides/architecture/modules.md, section 7; docs/decisions/0005-engineer-start.md).

  The Card `<repo>#<n>` gets one clone, `<folder>/<repo>-<n>`, cloned from `<repo_base>/<repo>.git`, and one detached
  `tmux` session, `card-<repo>-<n>`, that runs `claude` in the clone with its first prompt, the text of
  `priv/prompts/engineer/first.md` with the Card filled in (docs/decisions/0008-prompts-in-one-folder.md). The session is
  the guard: `running?/1` asks `tmux` for it, and a session outlives a Conductor restart.

  `claude` starts with Remote Control, and its session and its Remote Control both have the name of the `tmux` session,
  so the Owner sees each Engineer in the sidebar of the Claude desktop app (docs/decisions/0013-engineer-remote-control.md).

  The module builds every command as a program and its argument list, with no shell, so no part of a Card's name
  runs as a command. `git` makes the parent folders of the clone, and a folder that holds a clone already stays as it
  is, so an Engineer's work in it is never lost.

  Before each start, `start/1` accepts Claude Code's one-time dialogs for the clone in its settings file
  (`engineer/claude_code/settings.ex`), because nobody answers a dialog in an Engineer's session. It trusts the clone,
  not the Engineer folder: Claude Code looks for trust only up to the git root, and each clone is a git root.

  Config (`config :conductor, Conductor.Adapters.Engineer.ClaudeCode`): `folder`, `repo_base` and `claude_settings`,
  with fixed defaults in config/config.exs.
  """

  @behaviour Conductor.Adapters.Engineer

  alias Conductor.Adapters.Engineer.ClaudeCode.Settings
  alias Conductor.Prompts

  @typedoc "One command: the program (`git` or `tmux`, found on the `PATH`) and its arguments."
  @type command :: {:git | :tmux, [String.t()]}

  @impl true
  @doc "True when `tmux` has a session named exactly `card-<repo>-<n>`."
  @spec running?(String.t()) :: boolean()
  def running?(card),
    do: match?({:ok, _out}, run({:tmux, ["has-session", "-t", "=" <> session(card)]}))

  @impl true
  @doc """
  Accepts Claude Code's one-time dialogs, then runs the commands that start the Engineer of `card` in order, and stops
  at the first that fails: the clone, unless the folder holds one, then the session. A settings file that it cannot read
  or write starts no command.
  """
  @spec start(String.t()) :: :ok | {:error, term()}
  def start(card) do
    with :ok <-
           Settings.accept_dialogs(Path.expand(setting(:claude_settings)), Path.expand(dir(card))),
         do: Enum.reduce_while(commands(card), :ok, &run_next/2)
  end

  defp run_next(command, :ok) do
    case run(command) do
      {:ok, _out} -> {:cont, :ok}
      error -> {:halt, error}
    end
  end

  # Only start/1 calls it. The tests read the commands from the log of the stand-in tmux and from the clone
  # (docs/decisions/0016-no-test-helpers-in-lib.md).
  @spec commands(String.t()) :: [command()]
  defp commands(card) do
    {repo, _number} = parse(card)
    dir = dir(card)
    clone = {:git, ["clone", "--quiet", "#{setting(:repo_base)}/#{repo}.git", dir]}

    name = session(card)

    session =
      {:tmux,
       ["new-session", "-d", "-s", name, "-c", dir] ++
         ["claude", "--name", name, "--remote-control", name, prompt(card)]}

    if File.dir?(Path.join(dir, ".git")), do: [session], else: [clone, session]
  end

  # The clone of the Card: `<folder>/<repo>-<n>`.
  defp dir(card) do
    {repo, number} = parse(card)
    Path.join(setting(:folder), "#{repo}-#{number}")
  end

  defp prompt(card), do: Prompts.fill("engineer/first", card: card)

  defp session(card) do
    {repo, number} = parse(card)
    "card-#{repo}-#{number}"
  end

  defp parse(card) do
    [repo, number] = String.split(card, "#", parts: 2)
    {repo, number}
  end

  # The output of the command, or an error that names its program, its exit code and its output.
  defp run({:git, args}), do: result(:git, System.cmd("git", args, stderr_to_stdout: true))
  defp run({:tmux, args}), do: result(:tmux, System.cmd("tmux", args, stderr_to_stdout: true))

  defp result(_program, {out, 0}), do: {:ok, out}
  defp result(program, {out, code}), do: {:error, {program, code, String.trim(out)}}

  defp setting(key), do: :conductor |> Application.get_env(__MODULE__, []) |> Keyword.fetch!(key)
end
