defmodule Conductor.Adapters.AISession.ClaudeCode do
  @moduledoc """
  The Engineer module of Claude Code (guides/architecture/modules.md, section 7; docs/decisions/0005-engineer-start.md).

  Each Engineer runs as the Linux user of its Card, `card-<repo>-<n>` (`ClaudeCode.CardUser`, conductor#107;
  guides/architecture/security-and-policy.md, section 3). The kernel keeps every other Engineer out of that user's home
  (mode 0700), which holds all of the Card's files: the clone `~/<repo>-<n>`, cloned from `<repo_base>/<repo>.git`, the
  Engineer token, the Claude login and the scripts of the session. `start/2` makes the user with the root helper,
  and `stop/1` removes it with its home. Every other step runs as the Card's user through `sudo -u`, so Conductor's
  own files stay closed to the Engineer: the TechLead token, the memory that holds the secret of the tokens, and the
  database.

  The Card gets one detached `tmux` session, `card-<repo>-<n>`, on the `tmux` server of its user, that runs `claude` in
  the clone with its first prompt. The AI Session Adapter fills that prompt (conductor#103), and this module types the
  text it gets. The session is the guard: `running?/1` asks `tmux` for it, and a session outlives a Conductor restart.

  `claude` starts with Remote Control, and its session and its Remote Control both have the name of the `tmux` session,
  so the Owner sees each Engineer in the sidebar of the Claude desktop app (docs/decisions/0013-engineer-remote-control.md).

  The module builds every command as a program and its argument list, with no shell, so no part of a Card's name
  runs as a command. `git` makes the parent folders of the clone, and a folder that holds a clone already stays as it
  is, so an Engineer's work in it is never lost.

  Before each start, `start/2` fills the home of the Card's user (`ClaudeCode.CardHome`): the files of `home_files`,
  the `claude` program and login, Claude Code's settings with its one-time dialogs answered for the clone, because
  nobody answers a dialog in an Engineer's session (`ai_session/claude_code/settings.ex`), the scripts of the session,
  and a new Engineer token of the Card, so the Engineer proves itself to the API (conductor#97). The token holds while
  its Card is in Build or Review. `renew_logins/0` writes the login again into the home of each running Engineer, at
  each change of the Claude login of Conductor's user (`login_files/0`, `Conductor.Runtime.LoginWatch`, conductor#564).

  `fresh_start/2` types into the running session, with `tmux send-keys`: Escape, which empties the input line, then
  `/clear`, then the first prompt it gets (the FreshStart Command calls it only between turns, conductor#274), with a pause of `keys_pause` milliseconds before each key after the first
  (conductor#33). Text goes as literal keys (`-l`), and Enter as its own key, as the harness types into a session.

  `tell/2` types the text it gets, then Enter, into the running session: the prompt of a red CI (conductor#66), the
  notice of a new Input (conductor#57), or the TechLead's to-do list (conductor#275). A text of several lines goes as one
  bracketed paste (conductor#329): `tmux set-buffer` holds it, `tmux paste-buffer -p` pastes it, and Claude Code takes
  its line breaks as part of the prompt. Typed as keys, each line break is an Enter, which sends the prompt early. It types no Escape and no `/clear`: the Engineer keeps its session, and a busy
  Engineer reads the prompt after its turn. The Commands that type wait for the end of a turn: they read it in
  `Conductor.Turns`, which the StateKeeper writes from the hooks of the session (conductor#121).

  `stop/1` ends the Engineer the way a person does (conductor#58): it types `/exit` and Enter into the session, so
  Claude Code quits and tells claude.ai that the session ended, and the Engineer leaves the Owner's sidebar. A signal
  that ends Claude Code tells claude.ai nothing, and the sidebar entry stays for a long time. So it waits up to
  `stop_wait` milliseconds for the session to end, and only then ends it with `tmux kill-session`. Then it deletes the
  Card's user with its home and clone, whatever the clone holds: the Card's work lives in its pushed branch and its
  pull request (conductor#478). No user stays for its work. `stop/1` reads what is on the machine before each step, so
  a second call changes nothing.

  `restart/3` ends the session as `stop/1` does, keeps the user and its clone, and starts the session again in it, as
  `start/2` does (conductor#212). A restart that names a model writes it to the model file of the Card,
  `<folder>/<repo>-<n>.model`, and each start runs `claude` with `--model` on the model of that file, so the Engineer
  keeps its model after a Fresh Start and after a start that follows a crash. `stop/1` removes the file. `models/0`
  gives the models of the config, `models`, which a restart may name.

  `write_settings/3` writes the tool policy into the settings of a session (`ai_session/claude_code/policy_settings.ex`,
  conductor#72): the deny rules of the Authorizer policy for its Role, but those that a live grant lifts, a deny of
  each locked file that the Card does not name, and the hook that asks the API before each tool call. `start/2` writes
  the Engineer's settings after the clone and before the session, with no rule lifted; the SessionStart hook of the
  session then has the API write them with the live grants of its Account and the locked files of its Card
  (conductor#126). `file_facts/2` gives the API the facts of a file that an Engineer's tool call names: inside its
  clone, and ignored by git there (`ClaudeCode.FileFacts`).

  The hooks of each session are in its tool policy settings: each one sends its input to the API, whose EngineerState
  Sensor keeps the state of the session (conductor#121). No hook writes a state file. `engineers/0` lists the running
  Engineers: those of the Card users whose home holds the scripts of this module, so a user that another tool made is
  not listed.

  The session runs `claude` in the session wrapper (`ClaudeCode.Wrapper`, conductor#117). When `claude` ends, also
  after a crash, the wrapper sends the exit code and the start of the session to the API with the Card's token, then
  ends with the exit code of `claude`. A report that the API did not take goes to the log of the session,
  `~/<repo>-<n>.log`. The API then counts the tokens of the session with `token_use/2`.

  The TechLead's session (`:tech_lead`, conductor#291) uses the same steps where they fit: `start/2`, `restart/3`,
  `end_session/1`, `tell/2` and `running?/1` take it as they take a Card. It runs as the Linux user
  of Conductor, in the folder `<folder>/tech-lead` (`ClaudeCode.Place`), in the `tmux` session `tech-lead`, with Remote
  Control under that name. Its start makes the folder and trusts it in the Claude Code settings of Conductor's user; it
  clones nothing, writes no token (Conductor writes the TechLead token at each of its starts) and no tool
  policy (the settings job writes it at each start of Conductor and at each grant, so a start keeps the live grants).
  It runs `claude` with no session wrapper: the wrapper counts the tokens of a Card's sessions (conductor#117). Its
  `claude` gets the `conductor` MCP server, so it sends Conductor's Commands and Queries as tools
  (`ClaudeCode.Hook`, conductor#311).

  Config (`config :conductor, Conductor.Adapters.AISession.ClaudeCode`): `folder`, `repo_base`, `claude_settings`,
  `claude_login`, `homes`, `user_helper`, `home_files`, `keys_pause`, `stop_wait`, `api_urls`,
  `hook_secs` and `models`, with fixed defaults in config/config.exs.
  """

  @behaviour Conductor.Adapters.AISession

  alias Conductor.Adapters.AISession.ClaudeCode.CardHome
  alias Conductor.Adapters.AISession.ClaudeCode.Clone
  alias Conductor.Adapters.AISession.ClaudeCode.Config
  alias Conductor.Adapters.AISession.ClaudeCode.Engineers
  alias Conductor.Adapters.AISession.ClaudeCode.Place
  alias Conductor.Adapters.AISession.ClaudeCode.PolicySettings
  alias Conductor.Adapters.AISession.ClaudeCode.Programs
  alias Conductor.Adapters.AISession.ClaudeCode.Settings
  alias Conductor.Adapters.AISession.ClaudeCode.Wrapper

  # The pause in milliseconds between two reads of the session while stop/1 waits for Claude Code to quit.
  @stop_every 250

  @typedoc "One command: the program and its arguments, or a command of a Card's Linux user."
  @type command :: Programs.command()

  @impl true
  @doc """
  True when the `tmux` server of the session's user has a session named exactly `card-<repo>-<n>`, or `tech-lead` for
  the TechLead.
  """
  @spec running?(Place.session()) :: boolean()
  def running?(card),
    do:
      match?(
        {:ok, _out},
        Programs.run(tmux(card, ["has-session", "-t", "=" <> Place.session(card)]))
      )

  @impl true
  @doc """
  Makes the Linux user of `card` and fills its home, then runs the commands that start the Engineer of `card` with
  `prompt` as that user, in order, and stops at the first that fails: the clone, unless the folder holds one, the
  settings of the tool policy, then the session.
  """
  @spec start(Place.session(), String.t()) :: :ok | {:error, term()}
  def start(:tech_lead, prompt) do
    with {:ok, dir} <- Place.tech_lead_dir(),
         :ok <- Settings.accept_dialogs(Place.claude_settings(), dir, :conductor, %{}),
         {:ok, conductor} <- PolicySettings.conductor_server(config()),
         do:
           Programs.run_all([
             {:tmux, new_session(:tech_lead, dir) ++ claude(:tech_lead, conductor, prompt)}
           ])
  end

  def start(card, prompt) do
    user = Place.user(card)
    dir = Place.dir(card)

    with :ok <- CardHome.write(card, dir, config()),
         :ok <- Programs.run_all(clone(card, dir, user)),
         # The settings lift no rule and deny no locked file yet: the SessionStart hook of the session hands the write
         # with the live grants and the Card's locked files (conductor#126).
         :ok <- write_settings(card, [], []),
         {:ok, wrapper} <- Wrapper.programs(CardHome.script(card, "session_end.exs")),
         do: Programs.run_all([session_command(card, dir, prompt, wrapper)])
  end

  @impl true
  @doc """
  The tokens that the sessions of the Engineer of `card` used since `since` (Unix seconds), from the transcripts of
  Claude Code for its clone, in the folder `.claude/projects` of the Card's user (`ClaudeCode.Wrapper`).
  """
  @spec token_use(String.t(), integer()) ::
          {:ok, Conductor.Adapters.AISession.tokens()} | {:error, term()}
  def token_use(card, since),
    do: Wrapper.token_use(Place.projects(card), Place.dir(card), since, Place.user(card))

  @impl true
  @doc """
  The prompts of the TechLead's session since `since` (Unix seconds), from the transcripts of Claude Code for the
  TechLead's folder, which Conductor's own user reads (`ClaudeCode.Wrapper.prompts/3`, conductor#94).
  """
  @spec prompts(integer()) :: {:ok, [map()]} | {:error, term()}
  def prompts(since),
    do: Wrapper.prompts(Place.projects(:tech_lead), Place.dir(:tech_lead), since)

  @impl true
  @doc """
  Ends the Engineer of `card`: types `/exit` and Enter into its session when it runs, waits up to `stop_wait`
  milliseconds for Claude Code to quit, and ends the session only when it did not. Then deletes the Card's Linux user
  with its home and clone (`CardHome.delete/1`), whatever the clone holds: the Card's work lives in its pushed branch
  and its pull request (conductor#478).
  """
  @spec stop(String.t()) :: :ok | {:error, term()}
  def stop(card) do
    with :ok <- end_session(card),
         :ok <- CardHome.delete(card),
         do: Settings.forget_model(Place.model_file(card))
  end

  @impl true
  @doc """
  Ends the session of `card` as `stop/1` does, keeps its user and its clone, and starts the session again in the clone
  with `prompt`. A `model` goes to the model file of the Card first, so this start and each later one run on it; nil
  keeps the file as it is.
  """
  @spec restart(Place.session(), String.t(), String.t() | nil) :: :ok | {:error, term()}
  def restart(card, prompt, model) do
    with :ok <- end_session(card),
         :ok <- Settings.write_model(Place.model_file(card), model),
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
  @spec end_session(Place.session()) :: :ok | {:error, term()}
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
    with {:ok, _out} <-
           Programs.run(tmux(card, ["kill-session", "-t", "=" <> Place.session(card)])),
         do: :ok
  end

  @impl true
  @doc """
  Writes the settings of `session` (`:tech_lead`, or the Card of an Engineer as the Board names it): the deny
  rules of its Role but those of `lifted`, a deny of each edit of a locked file of `locked`, the hook before each tool
  call, and for the TechLead the hook of its chat. A Card whose Linux user has no home has no session to write: the
  next start writes its settings.
  """
  @spec write_settings(Place.session(), [String.t()], [String.t()]) :: :ok | {:error, term()}
  def write_settings(session, lifted, locked) do
    case Place.policy_session(session, config()) do
      {:ok, place} -> PolicySettings.write(session, lifted, locked, config(), place)
      :none -> :ok
      error -> error
    end
  end

  @impl true
  @doc """
  The file facts of `path` for the Engineer of `card`: whether it is inside the Card's clone, with each link followed,
  whether git ignores it there, and its path relative to the clone. The Engineer's Linux user reads them, as only it
  sees its home (`ClaudeCode.FileFacts`, conductor#126).
  """
  @spec file_facts(String.t(), String.t()) :: Conductor.Adapters.AISession.file_facts()
  def file_facts(card, path), do: Clone.file_facts(Place.dir(card), path, Place.user(card))

  @impl true
  @doc "The command prefixes that the settings of `session` allow with no prompt (conductor#226)."
  @spec allowed_commands(Place.session()) :: [String.t()]
  def allowed_commands(session) do
    {dir, user} = Place.session_dir(session)
    Settings.allowed_commands(dir, user)
  end

  @impl true
  @doc "Types Escape, `/clear` and `prompt` into the session of `card`, and stops at the first key that fails."
  @spec fresh_start(String.t(), String.t()) :: :ok | {:error, term()}
  def fresh_start(card, prompt),
    do: Programs.run_all(fresh_start_keys(card, prompt), setting(:keys_pause))

  @impl true
  @doc "Types `text`, then Enter, into the session of `card`: a text of several lines as one bracketed paste."
  @spec tell(Place.session(), String.t()) :: :ok | {:error, term()}
  def tell(card, text) do
    commands =
      if String.contains?(text, "\n"),
        do: paste(card, text) ++ send_keys(card, [["Enter"]]),
        else: send_keys(card, [["-l", text], ["Enter"]])

    Programs.run_all(commands, setting(:keys_pause))
  end

  @impl true
  @doc "The session `card-<repo>-<n>` of each running Engineer (`ClaudeCode.Engineers`)."
  @spec engineers() :: [String.t()]
  def engineers, do: Engineers.list(setting(:homes))

  @impl true
  @doc """
  Writes the Claude login of Conductor's user again into the home of each running Engineer's Linux user, so each
  Engineer keeps a login that holds (`ClaudeCode.Engineers`).
  """
  @spec renew_logins() :: :ok
  def renew_logins, do: Engineers.renew_logins(setting(:homes))

  @impl true
  @doc "The Claude login of Conductor's user (`claude_login`): a change of it renews the login of each Engineer."
  @spec login_files() :: [String.t()]
  def login_files, do: [Place.claude_login()]

  # The `tmux send-keys` commands of the Fresh Start of `card`, in order. Only fresh_start/2 calls it; the tests read
  # the keys from the log of the stand-in tmux (docs/decisions/0016-no-test-helpers-in-lib.md).
  @spec fresh_start_keys(String.t(), String.t()) :: [command()]
  defp fresh_start_keys(card, prompt) do
    send_keys(card, [["Escape"], ["-l", "/clear"], ["Enter"], ["-l", prompt], ["Enter"]])
  end

  # One `tmux send-keys` command into the session of `card` for each list of keys, in order.
  defp send_keys(card, keys_list) do
    target = "=" <> Place.session(card) <> ":"
    for keys <- keys_list, do: tmux(card, ["send-keys", "-t", target | keys])
  end

  # The `tmux` commands that paste `text` into the session of `card` as one bracketed paste, through a buffer of the
  # session's own name, which the paste deletes (`-d`).
  defp paste(card, text) do
    session = Place.session(card)

    [
      tmux(card, ["set-buffer", "-b", session, "--", text]),
      tmux(card, ["paste-buffer", "-p", "-d", "-b", session, "-t", "=" <> session <> ":"])
    ]
  end

  # A `tmux` command on the server of the Engineer's user.
  defp tmux(card, args), do: Place.command(card, {:tmux, args})

  # The clone of `card` in `dir`, unless the folder holds one. Only start/2 calls it. The tests read the commands from
  # the log of the stand-in tmux and from the clone (docs/decisions/0016-no-test-helpers-in-lib.md).
  defp clone(card, dir, user), do: Clone.commands(Place.source(card), dir, user)

  # The tmux session of `card`, which runs claude in its clone `dir` with `prompt`, in the session wrapper
  # (conductor#117), as the Card's Linux user. Its claude gets the `conductor` MCP server of its home, which sends the
  # Card's own token (conductor#341).
  defp session_command(card, dir, prompt, wrapper) do
    files = {CardHome.token_file(card), dir <> ".log"}
    claude = claude(card, CardHome.mcp_flags(card), prompt)

    Place.command(
      card,
      {:tmux, new_session(card, dir) ++ Wrapper.wrap(wrapper, card, files, claude, config())}
    )
  end

  # The `tmux` arguments that start the detached session of `session` in the folder `dir`.
  defp new_session(session, dir),
    do: ["new-session", "-d", "-s", Place.session(session), "-c", dir]

  # The `claude` command of `session`: its session and its Remote Control both have the name of the `tmux` session,
  # and it runs on the model of its model file, with the flags `flags` and `prompt` as its first prompt. The TechLead
  # runs the program of the AI Coding Tool (`Config.program/0`, conductor#622); an Engineer runs the copy of it in
  # the home of its Card's user (`ClaudeCode.Claude.program/1`).
  defp claude(session, flags, prompt) do
    name = Place.session(session)
    program = if session == :tech_lead, do: Config.program(), else: "claude"

    [program, "--name", name, "--remote-control", name] ++
      Settings.model_flags(Place.model_file(session)) ++ flags ++ [prompt]
  end

  defp setting(key), do: Config.setting(key)
  defp config, do: Config.all()
end
