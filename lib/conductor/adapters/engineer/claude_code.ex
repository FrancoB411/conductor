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

  Before each start, `start/1` also has `Conductor.Tokens` write a new Engineer token of the Card to the token folder
  (`<folder>/.tokens/<repo>-<n>`), so the Engineer proves itself to the API (conductor#97). The token holds while its
  Card is in Build or Review.

  `fresh_start/1` types into the running session, with `tmux send-keys`: Escape, which stops the Engineer's turn, then
  `/clear`, then the first prompt again, with a pause of `keys_pause` milliseconds before each key after the first
  (conductor#33). Text goes as literal keys (`-l`), and Enter as its own key, as the harness types into a session.

  `tell/2` types the prompt of a red CI, `priv/prompts/engineer/ci_red.md` with the Card and the commit filled in, then
  Enter, into the running session (conductor#66). It types no Escape and no `/clear`: the Engineer keeps its session,
  and a busy Engineer reads the prompt after its turn.

  `write_settings/2` writes the tool policy into the settings of a session (`engineer/claude_code/policy_settings.ex`,
  conductor#72): the deny rules of the Authorizer policy for its Role, but those that a live grant lifts, and the hook
  that asks the API before each tool call. `start/1` writes the Engineer's settings after the clone and before the
  session.

  `start/1` also writes the hooks of the Engineer to `<folder>/<repo>-<n>.settings.json`, and starts `claude` with
  `--settings` on it, so the hooks stay out of the clone and only the Engineer runs them (conductor#53). Each hook
  replaces the state line of the Card, `<folder>/<repo>-<n>.state`, with the time, the hook's name and its input
  (`ClaudeCode.Settings`). `engineers/0`
  lists the `card-*` sessions of `tmux` with the state line of each.

  Config (`config :conductor, Conductor.Adapters.Engineer.ClaudeCode`): `folder`, `repo_base`, `claude_settings`,
  `keys_pause`, `api_urls` and `hook_secs`, with fixed defaults in config/config.exs.
  """

  # shortcut: the state line is a file that the Poller reads, Card 8 replaces it with a webhook to the API.
  @behaviour Conductor.Adapters.Engineer

  alias Conductor.Adapters.Engineer.ClaudeCode.PolicySettings
  alias Conductor.Adapters.Engineer.ClaudeCode.Runner
  alias Conductor.Adapters.Engineer.ClaudeCode.Settings
  alias Conductor.Prompts

  @typedoc "One command: the program (`git` or `tmux`, found on the `PATH`) and its arguments."
  @type command :: Runner.command()

  @impl true
  @doc "True when `tmux` has a session named exactly `card-<repo>-<n>`."
  @spec running?(String.t()) :: boolean()
  def running?(card),
    do: match?({:ok, _out}, Runner.run({:tmux, ["has-session", "-t", "=" <> session(card)]}))

  @impl true
  @doc """
  Accepts Claude Code's one-time dialogs, then runs the commands that start the Engineer of `card` in order, and stops
  at the first that fails: the clone, unless the folder holds one, the settings of the tool policy, then the session.
  A settings file that it cannot read or write starts no command.
  """
  @spec start(String.t()) :: :ok | {:error, term()}
  def start(card) do
    with :ok <-
           Settings.accept_dialogs(Path.expand(setting(:claude_settings)), Path.expand(dir(card))),
         :ok <- Settings.write_hooks(hooks_file(card), state_file(card)),
         # shortcut: every Engineer runs as the Linux user of Conductor, so each Engineer can read every token file;
         # upgrade: conductor#107 gives each Card its own Linux user, and the token goes into that user's home.
         :ok <- Conductor.Tokens.write_engineer(card),
         :ok <- Runner.run_all(clone(card)),
         # shortcut: a new session lifts no rule, even when its Account has a live grant; upgrade: the start reads the
         # live grants, as the API does when a grant starts.
         :ok <- write_settings(PolicySettings.account(card), []),
         do: Runner.run_all([session_command(card)])
  end

  @impl true
  @doc """
  Writes the settings of the session of `account` (the TechLead's, or a Card's Engineer's `card-<repo>-<n>`): the deny
  rules of its Role but those of `lifted`, the hook before each tool call, and for the TechLead the hook of its chat.
  """
  @spec write_settings(String.t(), [String.t()]) :: :ok | {:error, term()}
  def write_settings(account, lifted),
    do: PolicySettings.write(account, lifted, Application.get_env(:conductor, __MODULE__, []))

  @impl true
  @doc "Types Escape, `/clear` and the first prompt into the session of `card`, and stops at the first key that fails."
  @spec fresh_start(String.t()) :: :ok | {:error, term()}
  def fresh_start(card), do: Runner.run_all(fresh_start_keys(card), setting(:keys_pause))

  @impl true
  @doc "Types the prompt of a red CI on `commit`, then Enter, into the session of `card`."
  @spec tell(String.t(), String.t()) :: :ok | {:error, term()}
  def tell(card, commit) do
    {_repo, number} = parse(card)
    text = Prompts.fill("engineer/ci_red", card: card, number: number, commit: commit)
    Runner.run_all(send_keys(card, [["-l", text], ["Enter"]]), setting(:keys_pause))
  end

  @impl true
  @doc """
  Each `card-<repo>-<n>` session of `tmux`, with its Card and the state line in its file, or nil before the first
  line. A `card-` session whose name does not end in `-<digits>` after a repo name is not a Card's, so it is not
  listed. No `tmux` server means no session.
  """
  @spec engineers() :: [{String.t(), String.t(), String.t() | nil}]
  def engineers do
    case Runner.run({:tmux, ["list-sessions", "-F", "\#{session_name}"]}) do
      {:ok, out} ->
        for "card-" <> name = session <- String.split(out, "\n", trim: true),
            name =~ ~r/\A.+-\d+\z/,
            card = card_of(name),
            do: {card, session, Settings.state_line(state_file(card))}

      {:error, _reason} ->
        []
    end
  end

  # The Card of the session name `<repo>-<digits>`: the number follows the last `-`, as a repo name may hold a `-`.
  defp card_of(name), do: String.replace(name, ~r/-(\d+)\z/, "#\\1")

  defp hooks_file(card), do: dir(card) <> ".settings.json"
  defp state_file(card), do: dir(card) <> ".state"

  # The `tmux send-keys` commands of the Fresh Start of `card`, in order. Only fresh_start/1 calls it; the tests read
  # the keys from the log of the stand-in tmux (docs/decisions/0016-no-test-helpers-in-lib.md).
  @spec fresh_start_keys(String.t()) :: [command()]
  defp fresh_start_keys(card) do
    send_keys(card, [["Escape"], ["-l", "/clear"], ["Enter"], ["-l", prompt(card)], ["Enter"]])
  end

  # One `tmux send-keys` command into the session of `card` for each list of keys, in order.
  defp send_keys(card, keys_list) do
    target = "=" <> session(card) <> ":"
    for keys <- keys_list, do: {:tmux, ["send-keys", "-t", target | keys]}
  end

  # The clone of `card`, unless its folder holds one. Only start/1 calls it. The tests read the commands from the log of
  # the stand-in tmux and from the clone (docs/decisions/0016-no-test-helpers-in-lib.md).
  @spec clone(String.t()) :: [command()]
  defp clone(card) do
    {repo, _number} = parse(card)
    dir = dir(card)

    if File.dir?(Path.join(dir, ".git")),
      do: [],
      else: [{:git, ["clone", "--quiet", "#{setting(:repo_base)}/#{repo}.git", dir]}]
  end

  # The tmux session of `card`, which runs claude in its clone.
  @spec session_command(String.t()) :: command()
  defp session_command(card) do
    name = session(card)

    {:tmux,
     ["new-session", "-d", "-s", name, "-c", dir(card)] ++
       ["claude", "--name", name, "--remote-control", name, "--settings", hooks_file(card)] ++
       [prompt(card)]}
  end

  # The clone of the Card: `<folder>/<repo>-<n>`.
  defp dir(card) do
    {repo, number} = parse(card)
    Path.join(setting(:folder), "#{repo}-#{number}")
  end

  defp prompt(card) do
    {_repo, number} = parse(card)
    Prompts.fill("engineer/first", card: card, number: number)
  end

  defp session(card) do
    {repo, number} = parse(card)
    "card-#{repo}-#{number}"
  end

  defp parse(card) do
    [repo, number] = String.split(card, "#", parts: 2)
    {repo, number}
  end

  defp setting(key), do: :conductor |> Application.get_env(__MODULE__, []) |> Keyword.fetch!(key)
end
