defmodule Conductor.Adapters.Engineer.ClaudeCode do
  @moduledoc """
  The Engineer module of Claude Code (guides/architecture/modules.md, section 7; docs/decisions/0005-engineer-start.md).

  The Card `<repo>#<n>` gets one clone, `<folder>/<repo>-<n>`, cloned from `<repo_base>/<repo>.git`, and one detached
  `tmux` session, `card-<repo>-<n>`, that runs `claude` in the clone with its first prompt. The Engineer Adapter fills
  that prompt (conductor#103), and this module types the text it gets. The session is the guard: `running?/1` asks `tmux` for it, and a session outlives a Conductor restart.

  `claude` starts with Remote Control, and its session and its Remote Control both have the name of the `tmux` session,
  so the Owner sees each Engineer in the sidebar of the Claude desktop app (docs/decisions/0013-engineer-remote-control.md).

  The module builds every command as a program and its argument list, with no shell, so no part of a Card's name
  runs as a command. `git` makes the parent folders of the clone, and a folder that holds a clone already stays as it
  is, so an Engineer's work in it is never lost.

  Before each start, `start/2` accepts Claude Code's one-time dialogs for the clone in its settings file
  (`engineer/claude_code/settings.ex`), because nobody answers a dialog in an Engineer's session. It trusts the clone,
  not the Engineer folder: Claude Code looks for trust only up to the git root, and each clone is a git root.

  Before each start, `start/2` also has `Conductor.Tokens` write a new Engineer token of the Card to the token folder
  (`<folder>/.tokens/<repo>-<n>`), so the Engineer proves itself to the API (conductor#97). The token holds while its
  Card is in Build or Review.

  `fresh_start/2` types into the running session, with `tmux send-keys`: Escape, which stops the Engineer's turn, then
  `/clear`, then the first prompt it gets, with a pause of `keys_pause` milliseconds before each key after the first
  (conductor#33). Text goes as literal keys (`-l`), and Enter as its own key, as the harness types into a session.

  `tell/2` types the text it gets, then Enter, into the running session: the prompt of a red CI (conductor#66), or the
  notice of a new Input (conductor#57). It types no Escape and no `/clear`: the Engineer keeps its session, and a busy
  Engineer reads the prompt after its turn. `between_turns?/1` reads the state line of the Card: the Engineer is
  between turns when the line is that of `Stop`, so the notice of an Input waits for it. An Engineer that sits idle
  after `Stop` stays between turns: Claude Code's idle `Notification` never replaces that line
  (`ClaudeCode.Settings.waits_for_prompt?/1`).

  `stop/1` ends the Engineer the way a person does (conductor#58): it types `/exit` and Enter into the session, so
  Claude Code quits and tells claude.ai that the session ended, and the Engineer leaves the Owner's sidebar. A signal
  that ends Claude Code tells claude.ai nothing, and the sidebar entry stays for a long time. So it waits up to
  `stop_wait` milliseconds for the session to end, and only then ends it with `tmux kill-session`. Then it removes the
  clone and its trust entry in the settings file, unless the clone holds work that is not pushed: a change that is not
  committed, or a commit that no branch of the remote holds. It judges the work by what the clone pushed, never by the
  commit IDs of the merge, so a rebase does not keep a clone. A clone that holds such work stays, with a warning.
  `stop/1` reads what is on the machine before each step, so a second call changes nothing.

  `restart/3` ends the session as `stop/1` does, keeps the clone, and starts the session again in it, as `start/2`
  does (conductor#212). A restart that names a model writes it to the model file of the Card,
  `<folder>/<repo>-<n>.model`, and each start runs `claude` with `--model` on the model of that file, so the Engineer
  keeps its model after a Fresh Start and after a start that follows a crash. `stop/1` removes the file. `models/0`
  gives the models of the config, `models`, which a restart may name.

  `write_settings/3` writes the tool policy into the settings of a session (`engineer/claude_code/policy_settings.ex`,
  conductor#72): the deny rules of the Authorizer policy for its Role, but those that a live grant lifts, a deny of
  each locked file that the Card does not name, and the hook that asks the API before each tool call. `start/2` writes
  the Engineer's settings after the clone and before the session, with no rule lifted; the SessionStart hook of the
  session then has the API write them with the live grants of its Account and the locked files of its Card
  (conductor#126). `file_facts/2` gives the API the facts of a file that an Engineer's tool call names: inside its
  clone, and ignored by git there (`ClaudeCode.FileFacts`).

  `start/2` also writes the hooks of the Engineer to `<folder>/<repo>-<n>.settings.json`, and starts `claude` with
  `--settings` on it, so the hooks stay out of the clone and only the Engineer runs them (conductor#53). Each hook
  replaces the state line of the Card, `<folder>/<repo>-<n>.state`, with the time, the hook's name and its input
  (`ClaudeCode.Settings`). `engineers/0`
  lists the `card-*` sessions of `tmux` with the state line of each.

  The session runs `claude` in the session wrapper (`ClaudeCode.Wrapper`, conductor#117). When `claude` ends, also
  after a crash, the wrapper sends the exit code and the start of the session to the API with the Card's token, then
  ends with the exit code of `claude`. A report that the API did not take goes to the log of the session,
  `<folder>/<repo>-<n>.log`. The API then counts the tokens of the session with `token_use/2`.

  Config (`config :conductor, Conductor.Adapters.Engineer.ClaudeCode`): `folder`, `repo_base`, `claude_settings`,
  `claude_projects`, `keys_pause`, `stop_wait`, `api_urls`, `hook_secs` and `models`, with fixed defaults in
  config/config.exs.
  """

  # shortcut: [sc-290e5447] the state line is a file that the Poller reads; the upgrade path is conductor#121
  @behaviour Conductor.Adapters.Engineer

  alias Conductor.Adapters.Engineer.ClaudeCode.Clone
  alias Conductor.Adapters.Engineer.ClaudeCode.FileFacts
  alias Conductor.Adapters.Engineer.ClaudeCode.PolicySettings
  alias Conductor.Adapters.Engineer.ClaudeCode.Programs
  alias Conductor.Adapters.Engineer.ClaudeCode.Settings
  alias Conductor.Adapters.Engineer.ClaudeCode.Wrapper

  # The pause in milliseconds between two reads of the session while stop/1 waits for Claude Code to quit.
  @stop_every 250

  @typedoc "One command: the program (`git` or `tmux`, found on the `PATH`) and its arguments."
  @type command :: Programs.command()

  @impl true
  @doc "True when `tmux` has a session named exactly `card-<repo>-<n>`."
  @spec running?(String.t()) :: boolean()
  def running?(card),
    do: match?({:ok, _out}, Programs.run({:tmux, ["has-session", "-t", "=" <> session(card)]}))

  @impl true
  @doc """
  Accepts Claude Code's one-time dialogs, then runs the commands that start the Engineer of `card` with `prompt` in
  order, and stops at the first that fails: the clone, unless the folder holds one, the settings of the tool policy,
  then the session. A settings file that it cannot read or write starts no command.
  """
  @spec start(String.t(), String.t()) :: :ok | {:error, term()}
  def start(card, prompt) do
    with :ok <-
           Settings.accept_dialogs(Path.expand(setting(:claude_settings)), Path.expand(dir(card))),
         :ok <- Settings.write_hooks(hooks_file(card), state_file(card)),
         # shortcut: [sc-d0da917d] every Engineer runs as the Linux user of Conductor, so each Engineer can read every
         # token file; the upgrade path is conductor#107
         :ok <- Conductor.Tokens.write_engineer(card),
         :ok <- Programs.run_all(clone(card)),
         # The settings lift no rule and deny no locked file yet: the SessionStart hook of the session hands the write
         # with the live grants and the Card's locked files (conductor#126).
         :ok <- write_settings(PolicySettings.account(card), [], []),
         {:ok, wrapper} <- Wrapper.install(config()),
         do: Programs.run_all([session_command(card, prompt, wrapper)])
  end

  @impl true
  @doc """
  The tokens that the sessions of the Engineer of `card` used since `since` (Unix seconds), from the transcripts of
  Claude Code for its clone, in the folder `claude_projects` (`ClaudeCode.Wrapper`).
  """
  @spec token_use(String.t(), integer()) ::
          {:ok, Conductor.Adapters.Engineer.tokens()} | {:error, term()}
  def token_use(card, since), do: Wrapper.token_use(setting(:claude_projects), dir(card), since)

  @impl true
  @doc """
  Ends the Engineer of `card`: types `/exit` and Enter into its session when it runs, waits up to `stop_wait`
  milliseconds for Claude Code to quit, and ends the session only when it did not. Then removes the clone and its
  trust entry, unless the clone holds work that is not pushed.
  """
  @spec stop(String.t()) :: :ok | {:error, term()}
  def stop(card) do
    with :ok <- end_session(card),
         :ok <- Clone.remove(dir(card), Path.expand(setting(:claude_settings))),
         do: Settings.forget_model(model_file(card))
  end

  @impl true
  @doc """
  Ends the session of `card` as `stop/1` does, keeps its clone, and starts the session again in the clone with
  `prompt`. A `model` goes to the model file of the Card first, so this start and each later one run on it; nil keeps
  the file as it is.
  """
  @spec restart(String.t(), String.t(), String.t() | nil) :: :ok | {:error, term()}
  def restart(card, prompt, model) do
    with :ok <- end_session(card),
         :ok <- Settings.write_model(model_file(card), model),
         do: start(card, prompt)
  end

  @impl true
  @doc "The models that a restart may name: `models` of the config."
  @spec models() :: [String.t()]
  def models, do: setting(:models)

  @impl true
  @doc """
  Types `/exit` into the running session of `card`, then waits up to `stop_wait` milliseconds for it to end, and ends
  it when it does not. It keeps the clone. With no session, it does nothing.
  """
  @spec end_session(String.t()) :: :ok | {:error, term()}
  def end_session(card) do
    if running?(card) do
      _typed =
        Programs.run_all(send_keys(card, [["-l", "/exit"], ["Enter"]]), setting(:keys_pause))

      ended? = Programs.wait_until(fn -> not running?(card) end, setting(:stop_wait), @stop_every)
      if ended?, do: :ok, else: kill_session(card)
    else
      :ok
    end
  end

  # A failed kill fails the Stop Command, and ObanUniqueJob retries it: the retry reads the session again first.
  defp kill_session(card) do
    with {:ok, _out} <- Programs.run({:tmux, ["kill-session", "-t", "=" <> session(card)]}),
         do: :ok
  end

  @impl true
  @doc """
  Writes the settings of the session of `account` (the TechLead's, or a Card's Engineer's `card-<repo>-<n>`): the deny
  rules of its Role but those of `lifted`, a deny of each edit of a locked file of `locked`, the hook before each tool
  call, and for the TechLead the hook of its chat.
  """
  @spec write_settings(String.t(), [String.t()], [String.t()]) :: :ok | {:error, term()}
  def write_settings(account, lifted, locked),
    do:
      PolicySettings.write(
        account,
        lifted,
        locked,
        Application.get_env(:conductor, __MODULE__, [])
      )

  @impl true
  @doc """
  The file facts of `path` for the Engineer of `card`: whether it is inside the Card's clone, with each link followed,
  whether git ignores it there, and its path relative to the clone (`ClaudeCode.FileFacts`, conductor#126).
  """
  @spec file_facts(String.t(), String.t()) :: Conductor.Adapters.Engineer.file_facts()
  def file_facts(card, path), do: FileFacts.of(dir(card), path)

  @impl true
  @doc "The command prefixes that the settings of the session of `account` allow with no prompt (conductor#226)."
  @spec allowed_commands(String.t()) :: [String.t()]
  def allowed_commands(account),
    do: PolicySettings.allowed_commands(account, Application.get_env(:conductor, __MODULE__, []))

  @impl true
  @doc "Types Escape, `/clear` and `prompt` into the session of `card`, and stops at the first key that fails."
  @spec fresh_start(String.t(), String.t()) :: :ok | {:error, term()}
  def fresh_start(card, prompt),
    do: Programs.run_all(fresh_start_keys(card, prompt), setting(:keys_pause))

  @impl true
  @doc "Types `text`, then Enter, into the session of `card`."
  @spec tell(String.t(), String.t()) :: :ok | {:error, term()}
  def tell(card, text),
    do: Programs.run_all(send_keys(card, [["-l", text], ["Enter"]]), setting(:keys_pause))

  @impl true
  @doc """
  True when the state line of `card` shows that Claude Code ended its turn and waits for a prompt: the line of `Stop`,
  also after the Engineer sat idle for a while. False with no line, or a line it cannot read.
  """
  @spec between_turns?(String.t()) :: boolean()
  def between_turns?(card), do: Settings.waits_for_prompt?(state_file(card))

  @impl true
  @doc """
  Each `card-<repo>-<n>` session of `tmux`, with its Card and the state line in its file, or nil before the first
  line. A `card-` session whose name does not end in `-<digits>` after a repo name is not a Card's, so it is not
  listed. No `tmux` server means no session.
  """
  @spec engineers() :: [{String.t(), String.t(), String.t() | nil}]
  def engineers do
    case Programs.run({:tmux, ["list-sessions", "-F", "\#{session_name}"]}) do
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
  defp model_file(card), do: dir(card) <> ".model"

  defp state_file(card), do: dir(card) <> ".state"
  defp log_file(card), do: dir(card) <> ".log"

  # The `tmux send-keys` commands of the Fresh Start of `card`, in order. Only fresh_start/2 calls it; the tests read
  # the keys from the log of the stand-in tmux (docs/decisions/0016-no-test-helpers-in-lib.md).
  @spec fresh_start_keys(String.t(), String.t()) :: [command()]
  defp fresh_start_keys(card, prompt) do
    send_keys(card, [["Escape"], ["-l", "/clear"], ["Enter"], ["-l", prompt], ["Enter"]])
  end

  # One `tmux send-keys` command into the session of `card` for each list of keys, in order.
  defp send_keys(card, keys_list) do
    target = "=" <> session(card) <> ":"
    for keys <- keys_list, do: {:tmux, ["send-keys", "-t", target | keys]}
  end

  # The clone of `card`, unless its folder holds one. Only start/2 calls it. The tests read the commands from the log of
  # the stand-in tmux and from the clone (docs/decisions/0016-no-test-helpers-in-lib.md).
  @spec clone(String.t()) :: [command()]
  defp clone(card) do
    {repo, _number} = parse(card)
    Clone.commands("#{setting(:repo_base)}/#{repo}.git", dir(card))
  end

  # The tmux session of `card`, which runs claude in its clone with `prompt`, in the session wrapper (conductor#117).
  @spec session_command(String.t(), String.t(), Wrapper.programs()) :: command()
  defp session_command(card, prompt, wrapper) do
    name = session(card)
    token_file = Conductor.Tokens.file(String.replace(card, "#", "-"))

    claude =
      ["claude", "--name", name, "--remote-control", name, "--settings", hooks_file(card)] ++
        Settings.model_flags(model_file(card)) ++ [prompt]

    {:tmux,
     ["new-session", "-d", "-s", name, "-c", dir(card)] ++
       Wrapper.wrap(wrapper, card, {token_file, log_file(card)}, claude, config())}
  end

  # The clone of the Card: `<folder>/<repo>-<n>`.
  defp dir(card) do
    {repo, number} = parse(card)
    Path.join(setting(:folder), "#{repo}-#{number}")
  end

  defp session(card) do
    {repo, number} = parse(card)
    "card-#{repo}-#{number}"
  end

  defp parse(card) do
    [repo, number] = String.split(card, "#", parts: 2)
    {repo, number}
  end

  # Each key has a fixed default in config/config.exs.
  defp setting(key), do: config()[key]

  defp config, do: Application.get_env(:conductor, __MODULE__, [])
end
