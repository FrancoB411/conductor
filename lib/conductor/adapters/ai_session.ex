defmodule Conductor.Adapters.AISession do
  @moduledoc """
  Starts the Engineer of a Card, gives it a Fresh Start, tells it that CI ended red or that an Input arrived, ends it,
  and lists the running Engineers with their state lines (guides/architecture/modules.md, section 7). The StartEngineer, FreshStart,
  TellEngineer, NotifyEngineer and StopEngineer Commands act through it, and the Engineers Sensor reads through it.

  Each AI coding tool is one module that implements this behaviour, as each Git host is one module of the GitHost
  Adapter. The module builds every command it runs in Elixir: no shell script, and no command string in config. The
  config names the module in use (`config :conductor, :ai_session`): `Conductor.Adapters.AISession.ClaudeCode`
  (`ai_session/claude_code.ex`). The tests name the test Engineer (`test/support/fake_ai_session.ex`).

  The prompt of a start, of a Fresh Start and of a red CI belongs to no tool
  (docs/decisions/0008-prompts-in-one-folder.md), so this module fills `priv/prompts/engineer/first.md` and `priv/prompts/engineer/ci_red.md` with the Card, and the
  prompt of red CI with the red commit; that prompt tells the Engineer to read the failed checks with the tool
  `ci_log` (conductor#274, conductor#526). The tool's module types the text it gets (conductor#103). The first prompt
  lists the lines of the Card's `### Enforced Rules` as tasks, with `priv/prompts/engineer/enforced_rules.md`
  (conductor#260): the Command that starts the Engineer gets them from the Card text of its job, since no Adapter
  reads the Card for another. The first prompt of an Engineer of a Card of an Epic holds the Epic's Feature too, with
  `priv/prompts/engineer/epic.md` (conductor#201): that Command gets it from its job the same way (conductor#526). Only the delivery belongs to the tool: each tool's `tell/2`
  types a text its own way. Whether a session is between turns comes from its hooks, which reach the API
  (`Conductor.Turns`, conductor#121), so the notice of an Input waits for the end of a turn on any tool (conductor#57).

  The restart of one Card's Engineer (`restart/3`, conductor#212) may swap its model or its tool. The config lists the
  tools by name (`config :conductor, :ai_session_tools`, a map of each name to its module), and each tool's module lists
  its models (`models/0`). A Card's Engineer runs on the tool whose module runs it; a Card whose Engineer runs on no
  tool gets the tool of `config :conductor, :ai_session`.

  The TechLead runs as one more session of this Adapter (conductor#291): each tool's `start/2`, `restart/3`,
  `end_session/1`, `tell/2` and `running?/1` take `:tech_lead` as they take a Card, so a tool that starts an Engineer starts the TechLead too, with no code of its own for the TechLead. `start_tech_lead/0` starts it on
  the tool that `config :conductor, :tech_lead_tool` names (a name of `:ai_session_tools`; nil names the default tool),
  and `restart_tech_lead/3` ends it and starts it again, and may swap its model or its tool, as `restart/5` does for a
  Card. Its first prompt names its hand-off: `priv/prompts/tech_lead/first.md` with the newest file of the hand-off
  folder (`config :conductor, :tech_lead_handoffs`), or with the file that a restart names. With no hand-off, as on a
  new install, it is `priv/prompts/tech_lead/introduce.md`, which asks the TechLead to introduce itself to the Owner.
  `tell_to_do/1` types the TechLead's to-do list into its session with `priv/prompts/tech_lead/to_do.md`; the hooks of
  the TechLead's session tell Conductor that the TechLead read the list (conductor#275, conductor#121).
  """

  alias Conductor.Prompts

  @typedoc "A Card, named as `<repo>#<number>`."
  @type card :: String.t()

  @typedoc "A session of this Adapter: the Engineer of a Card, named by its Card, or the TechLead (conductor#291)."
  @type session :: card() | :tech_lead

  @typedoc "The lines of the Card's `### Enforced Rules`, which the first prompt lists as tasks (conductor#260)."
  @type enforced_rules :: [String.t()]

  @typedoc "The Epic of a Card and the text of its Feature, for the first prompt; nil for a Card of no Epic."
  @type epic :: %{epic: String.t(), feature: String.t()} | nil

  @typedoc "The tokens of a session (conductor#117)."
  @type tokens :: %{
          input: non_neg_integer(),
          cache_write: non_neg_integer(),
          output: non_neg_integer(),
          cache_read: non_neg_integer()
        }

  @typedoc """
  The file facts of one path that an Engineer's tool call names (conductor#126): `inside` the Card's clone, `ignored`
  by git there, and `relative`, the path relative to the clone, or nil outside it.
  """
  @type file_facts :: %{inside: boolean(), ignored: boolean(), relative: String.t() | nil}

  @doc "True when the session runs: an Engineer on the Card, or the TechLead. The answer outlives a Conductor restart."
  @callback running?(session()) :: boolean()

  @doc """
  Starts the Engineer of the Card in the Card's own clone, or the TechLead in its own folder, with `prompt` as its first
  prompt.
  """
  @callback start(session(), prompt :: String.t()) :: :ok | {:error, term()}

  @doc """
  Ends the session of the Card's Engineer when it runs, keeps the Card's clone, and starts the Engineer again in it
  with `prompt`, its first prompt. `model` names the model of the new session; nil keeps the model that the Card's
  Engineer had (conductor#212).
  """
  @callback restart(session(), prompt :: String.t(), model :: String.t() | nil) ::
              :ok | {:error, term()}

  @doc "Ends the session of the Card's Engineer when it runs, and keeps the Card's clone (conductor#212)."
  @callback end_session(session()) :: :ok | {:error, term()}

  @doc "The names of the models that a restart may give the tool's Engineer, from the config (conductor#212)."
  @callback models() :: [String.t()]

  @doc "Clears the session of the Card's running Engineer, then gives it `prompt`, its first prompt, again."
  @callback fresh_start(card(), prompt :: String.t()) :: :ok | {:error, term()}

  @doc """
  Types `text` into the session of the Card's running Engineer, or of the TechLead, as its next prompt, and keeps its
  session: the prompt of a red CI, the notice of a new Input (conductor#57), or the TechLead's to-do list. A text of
  several lines is one prompt (conductor#329).
  """
  @callback tell(session(), text :: String.t()) :: :ok | {:error, term()}

  @doc """
  Ends the Engineer of the Card the way a person does, when it runs, then deletes the Card's clone with all it holds
  (conductor#58, conductor#478). It works from what is on the machine, so a second call changes nothing.
  """
  @callback stop(card()) :: :ok | {:error, term()}

  @doc """
  Writes the settings of `session` (the TechLead's, or the Engineer's of a Card, named by the Card as the Board names
  it): the deny rules of the tool policy but those of `lifted`, a deny of each locked file of `locked` (conductor#126),
  and the hook that asks the API before each tool call (conductor#72).
  """
  @callback write_settings(session(), lifted :: [String.t()], locked :: [String.t()]) ::
              :ok | {:error, term()}

  @doc """
  The file facts of `path`, a file that a tool call of the Engineer of the Card names (conductor#126): whether the path,
  resolved against the Card's clone with its links, is inside the clone, whether git ignores it there, and the path
  relative to the clone (nil outside it).
  """
  @callback file_facts(card(), path :: String.t()) :: file_facts()

  @doc """
  The command prefixes that the settings of `session` allow with no prompt: the Stop hook of the TechLead refuses a
  reply that hands the Owner such a command (conductor#226).
  """
  @callback allowed_commands(session()) :: [String.t()]

  @doc """
  The name of the session of each running Engineer, `card-<repo>-<n>` (conductor#53). The name is lowercase, so the
  caller reads its Card with the Board's Cards (`Conductor.Scope.card_of/2`, conductor#327). The state of each session
  comes from its hooks, which reach the API (conductor#121).
  """
  @callback engineers() :: [String.t()]

  @doc """
  The tokens that the sessions of the Card's Engineer used since `since` (Unix seconds), from the tool's own record:
  fresh input, input written to the cache, output, and input read from the cache (conductor#117).
  """
  @callback token_use(card(), since :: integer()) :: {:ok, tokens()} | {:error, term()}

  @typedoc "One prompt of the TechLead's session: its time in Unix seconds, and its text."
  @type prompt :: %{at: integer(), text: String.t()}

  @doc """
  The prompts of the TechLead's session since `since` (Unix seconds), from the tool's own chat log (conductor#94): only
  prompts, never tool output or file text. The tool decides no sender: `Conductor.Core.EngineerState.from/2` names it
  (conductor#524).
  """
  @callback prompts(since :: integer()) :: {:ok, [prompt()]} | {:error, term()}

  @typedoc "One text reply of the TechLead: its time in Unix seconds, and its text."
  @type reply :: %{at: integer(), text: String.t()}

  @doc """
  The text replies of the TechLead's session since `since` (Unix seconds), from the tool's own chat log
  (conductor#596): only what the TechLead wrote to the Owner, never its thoughts or a tool call.
  """
  @callback replies(since :: integer()) :: {:ok, [reply()]} | {:error, term()}

  @doc """
  Renews the login of the AI coding tool of each running Engineer, when the tool keeps a copy of it for each Engineer
  (conductor#107). `Conductor.Runtime.LoginWatch` calls it at each change of a file of `login_files/0` (conductor#564).
  """
  @callback renew_logins() :: :ok

  @doc "The login files of the AI coding tool whose change renews the logins of the Engineers (conductor#564)."
  @callback login_files() :: [Path.t()]

  @optional_callbacks renew_logins: 0, login_files: 0

  @doc "True when an Engineer runs on `card`."
  @spec running?(card()) :: boolean()
  def running?(card), do: Enum.any?(modules(), & &1.running?(card))

  @doc """
  Starts the Engineer of `card` in its clone, with its first prompt, which lists `enforced_rules` as tasks and holds
  the Feature of `epic`.
  """
  @spec start(card(), enforced_rules(), epic()) :: :ok | {:error, term()}
  def start(card, enforced_rules, epic),
    do: engineer(card).start(card, first_prompt(card, enforced_rules, epic))

  @typedoc """
  The reason of a Fresh Start, whose prompt follows the first prompt: CI ended red on `commit` (conductor#274), or the
  code review of `commit` failed (conductor#165). nil names no reason, so the first prompt goes alone.
  """
  @type reason :: {:ci_red, commit :: String.t()} | {:review, commit :: String.t()} | nil

  @doc """
  Clears the session of the Engineer of `card`, and gives it its first prompt again, which lists `enforced_rules` as
  tasks and holds the Feature of `epic`, as at the start. The prompt of the `reason` follows the first prompt: the
  prompt of red CI, `priv/prompts/engineer/ci_red.md`, which names the red commit and the tool `ci_log` (conductor#274),
  or the prompt of a failed review, `priv/prompts/engineer/review_failed.md` (conductor#165).
  """
  @spec fresh_start(card(), reason(), enforced_rules(), epic()) :: :ok | {:error, term()}
  def fresh_start(card, reason, enforced_rules, epic) do
    prompt =
      Enum.join(
        [first_prompt(card, enforced_rules, epic) | List.wrap(reason_prompt(card, reason))],
        "\n\n"
      )

    engineer(card).fresh_start(card, prompt)
  end

  defp reason_prompt(_card, nil), do: nil

  defp reason_prompt(card, {:ci_red, commit}), do: ci_red(card, commit)

  defp reason_prompt(card, {:review, commit}),
    do: Prompts.fill("engineer/review_failed", card: card, commit: commit)

  @doc """
  Tells the Engineer of `card` that CI ended red on `commit`: the prompt `priv/prompts/engineer/ci_red.md`, which tells
  it to read the failed checks with the tool `ci_log`.
  """
  @spec tell_red_ci(card(), String.t()) :: :ok | {:error, term()}
  def tell_red_ci(card, commit), do: tell(card, ci_red(card, commit))

  # The prompt of red CI: the red commit, and the tool `ci_log` that reads its failed checks (conductor#274).
  defp ci_red(card, commit) do
    [_repo, number] = String.split(card, "#", parts: 2)
    Prompts.fill("engineer/ci_red", card: card, number: number, commit: commit)
  end

  @doc """
  Tells the Engineer of `card` that the GitHost cannot update the branch at `commit` from master, with the GitHost's
  `reason` (conductor#49): the prompt `priv/prompts/engineer/merge_conflict.md`.
  """
  @spec tell_conflict(card(), String.t(), String.t()) :: :ok | {:error, term()}
  def tell_conflict(card, commit, reason),
    do:
      tell(
        card,
        Prompts.fill("engineer/merge_conflict", card: card, commit: commit, reason: reason)
      )

  @doc """
  Tells the Engineer of `card` of a new Input (conductor#57): the prompt `priv/prompts/engineer/<input>.md`, filled
  with `detail`. `card_changed` names the sections that changed; `new_comment` and `new_pull_request_comment` hold
  the Comment's text. Any other kind gives `{:error, {:unknown_input, input}}` and types nothing.
  """
  @spec tell_input(card(), String.t(), String.t()) :: :ok | {:error, term()}
  def tell_input(card, "card_changed", detail),
    do: tell(card, Prompts.fill("engineer/card_changed", card: card, sections: detail))

  def tell_input(card, input, detail) when input in ["new_comment", "new_pull_request_comment"],
    do: tell(card, Prompts.fill("engineer/" <> input, card: card, comment: detail))

  def tell_input(_card, input, _detail), do: {:error, {:unknown_input, input}}

  @doc """
  Tells the Engineer of `card` that the Epic test does not hold the newest Feature of `epic` (conductor#201): the
  prompt `priv/prompts/engineer/epic_test.md`, which names the feature file `feature` and the runner `runner` of the
  Epic test.
  """
  @spec tell_epic_test(card(), String.t(), String.t(), String.t()) :: :ok | {:error, term()}
  def tell_epic_test(card, epic, feature, runner),
    do:
      tell(
        card,
        Prompts.fill("engineer/epic_test",
          card: card,
          epic: epic,
          feature: feature,
          runner: runner
        )
      )

  defp tell(card, text), do: engineer(card).tell(card, text)

  @doc "Ends the Engineer of `card` when it runs, then deletes its clone with all it holds (conductor#478)."
  @spec stop(card()) :: :ok | {:error, term()}
  def stop(card), do: engineer(card).stop(card)

  @doc """
  Writes the settings of `session`, with the deny rules `lifted` left out and the locked files `locked` denied.
  """
  @spec write_settings(session(), [String.t()], [String.t()]) :: :ok | {:error, term()}
  def write_settings(session, lifted, locked),
    do: default().write_settings(session, lifted, locked)

  @doc "The file facts of `path` for the Engineer of `card`: inside its clone, ignored by git, and its relative path."
  @spec file_facts(card(), String.t()) :: file_facts()
  def file_facts(card, path), do: engineer(card).file_facts(card, path)

  @doc """
  The login files of each tool that keeps a copy of the login for each Engineer: a change of one renews the logins
  (`renew_logins/0`, conductor#564).
  """
  @spec login_files() :: [Path.t()]
  def login_files do
    for module <- modules(),
        Code.ensure_loaded?(module),
        function_exported?(module, :login_files, 0),
        file <- module.login_files(),
        uniq: true,
        do: file
  end

  @doc "Renews the login of each running Engineer of each tool that keeps a copy of the login for each Engineer."
  @spec renew_logins() :: :ok
  def renew_logins do
    for module <- modules(),
        Code.ensure_loaded?(module),
        function_exported?(module, :renew_logins, 0),
        do: :ok = module.renew_logins()

    :ok
  end

  @doc "The command prefixes that the settings of `session` allow, by the default tool."
  @spec allowed_commands(session()) :: [String.t()]
  def allowed_commands(session), do: default().allowed_commands(session)

  @doc "The name of the session of each running Engineer of each tool."
  @spec engineers() :: [String.t()]
  def engineers, do: Enum.flat_map(modules(), & &1.engineers())

  @doc """
  The tokens that the sessions of the Engineer of `card` used since `since` (Unix seconds), from the default tool: the
  API asks after the session ended, so no tool runs the Engineer then.
  """
  @spec token_use(card(), integer()) :: {:ok, tokens()} | {:error, term()}
  def token_use(card, since), do: default().token_use(card, since)

  @doc """
  The prompts of the TechLead's session from `from` (included) to `to` (excluded), from the default tool, which runs
  the TechLead (conductor#94).
  """
  @spec prompts(DateTime.t(), DateTime.t()) :: {:ok, [prompt()]} | {:error, term()}
  def prompts(from, to), do: from |> DateTime.to_unix() |> default().prompts() |> before(to)

  @doc """
  The text replies of the TechLead's session from `from` (included) to `to` (excluded), from the default tool, which
  runs the TechLead (conductor#596).
  """
  @spec replies(DateTime.t(), DateTime.t()) :: {:ok, [reply()]} | {:error, term()}
  def replies(from, to), do: from |> DateTime.to_unix() |> default().replies() |> before(to)

  # The lines of a chat log before `to`, or the error of its read.
  defp before({:ok, lines}, to),
    do: {:ok, Enum.filter(lines, &(&1.at < DateTime.to_unix(to)))}

  defp before(error, _to), do: error

  @doc """
  Ends the session of the Engineer of `card`, keeps its clone, and starts it again with its first prompt, which lists
  `enforced_rules` as tasks (conductor#212): on the tool named `tool`, or on its own tool for nil, with the model named
  `model`, or with its own model for nil. A name that the config does not list starts nothing, and the error names the listed values. A swap of
  the tool ends the session on the old tool first. The first prompt holds the Feature of `epic`, as at the start.
  """
  @spec restart(card(), String.t() | nil, String.t() | nil, enforced_rules(), epic()) ::
          :ok | {:error, String.t() | term()}
  def restart(card, model, tool, enforced_rules, epic) do
    with {:ok, module} <- tool_module(card, tool),
         :ok <- model_listed(module, model),
         :ok <- end_on_other_tool(card, module),
         do: module.restart(card, first_prompt(card, enforced_rules, epic), model)
  end

  @doc "True when the TechLead's session runs on any tool (conductor#291)."
  @spec tech_lead_running?() :: boolean()
  def tech_lead_running?, do: Enum.any?(modules(), & &1.running?(:tech_lead))

  @doc """
  Types the TechLead's to-do list into its session (conductor#275): the prompt `priv/prompts/tech_lead/to_do.md`, with
  the list's fingerprint, the time of the list, the count of its items, and its items, one numbered block for each
  (`Conductor.Core.ToDo.text/1`, conductor#329).
  """
  @spec tell_to_do(%{
          fingerprint: String.t(),
          count: pos_integer(),
          text: String.t(),
          at: String.t()
        }) ::
          :ok | {:error, term()}
  def tell_to_do(%{fingerprint: fingerprint, count: count, text: text, at: at}),
    do:
      tell(
        :tech_lead,
        Prompts.fill("tech_lead/to_do",
          fingerprint: fingerprint,
          time: at,
          count: count_text(count),
          items: text
        )
      )

  defp count_text(1), do: "1 item."
  defp count_text(count), do: "#{count} items."

  @doc """
  Starts the TechLead on the tool of `config :conductor, :tech_lead_tool`, with its first prompt: the newest hand-off of
  the hand-off folder, or the introduction when the folder holds none (conductor#291). A tool name that the config does
  not list starts nothing, and the error names the listed values.
  """
  @spec start_tech_lead() :: :ok | {:error, String.t() | term()}
  def start_tech_lead do
    with {:ok, module} <- tool_module(nil, Application.get_env(:conductor, :tech_lead_tool)),
         do: module.start(:tech_lead, tech_lead_prompt(newest_handoff()))
  end

  @doc """
  Ends the TechLead's session and starts it again with the first prompt that names `handoff`, a file of its hand-off;
  nil names the newest hand-off of the folder (conductor#291). `model` and `tool` swap its model and its tool, as
  `restart/5` does for a Card; nil keeps its own. A swap of the tool ends the session on the old tool first.
  """
  @spec restart_tech_lead(String.t() | nil, String.t() | nil, String.t() | nil) ::
          :ok | {:error, String.t() | term()}
  def restart_tech_lead(handoff, model, tool) do
    with {:ok, module} <- tech_lead_module(tool),
         :ok <- model_listed(module, model),
         :ok <- end_on_other_tool(:tech_lead, module),
         do: module.restart(:tech_lead, tech_lead_prompt(handoff || newest_handoff()), model)
  end

  defp handoff_folder, do: Application.get_env(:conductor, :tech_lead_handoffs)

  # The tool named `tool`; for nil, the tool that runs the TechLead, else the TechLead's tool of the config.
  defp tech_lead_module(nil) do
    case Enum.find(modules(), & &1.running?(:tech_lead)) do
      nil -> tool_module(nil, Application.get_env(:conductor, :tech_lead_tool))
      module -> {:ok, module}
    end
  end

  defp tech_lead_module(tool), do: tool_module(nil, tool)

  defp tech_lead_prompt(nil),
    do: Prompts.fill("tech_lead/introduce", folder: handoff_folder() || "not set")

  defp tech_lead_prompt(handoff), do: Prompts.fill("tech_lead/first", handoff: handoff)

  @doc """
  The newest file of the hand-off folder (`config :conductor, :tech_lead_handoffs`), by the time of its last change;
  nil when the folder holds none. The TechLead's first prompt and its start text name it (conductor#81).
  """
  # The folder comes from the app's config.
  # sobelow_skip ["Traversal.FileModule"]
  @spec newest_handoff() :: Path.t() | nil
  def newest_handoff do
    folder = handoff_folder()

    with true <- is_binary(folder),
         {:ok, names} <- File.ls(folder),
         [_ | _] = files <-
           for(name <- names, path = Path.join(folder, name), File.regular?(path), do: path) do
      Enum.max_by(files, &{File.stat!(&1, time: :posix).mtime, &1})
    else
      _none -> nil
    end
  end

  @doc """
  `:ok` when the config lists the tool named `tool` and that tool lists the model named `model`; nil names the default
  tool, or the model the Engineer has. Else an error that names the listed values. The API asks it before it keeps a
  restart, so a wrong name gets its answer at once.
  """
  @spec check_choice(String.t() | nil, String.t() | nil) :: :ok | {:error, String.t()}
  def check_choice(model, tool) do
    with {:ok, module} <- tool_module(nil, tool), do: model_listed(module, model)
  end

  @doc "The name of each tool that a restart may swap an Engineer to, as the config lists them."
  @spec tools() :: [String.t()]
  def tools, do: tool_list() |> Map.keys() |> Enum.sort()

  @doc "The name of each model of the default tool, which a restart may give an Engineer."
  @spec models() :: [String.t()]
  def models, do: default().models()

  # The module of the tool named `tool`; for nil, the module that runs the Engineer of `card`.
  defp tool_module(card, nil), do: {:ok, engineer(card)}

  defp tool_module(_card, tool) do
    case Map.fetch(tool_list(), tool) do
      {:ok, module} -> {:ok, module}
      :error -> {:error, "no tool named #{tool}; the tools are " <> Enum.join(tools(), ", ")}
    end
  end

  defp model_listed(_module, nil), do: :ok

  defp model_listed(module, model) do
    if model in module.models(),
      do: :ok,
      else:
        {:error, "no model named #{model}; the models are " <> Enum.join(module.models(), ", ")}
  end

  # A swap of the tool: the session on the old tool ends first, so one Card never has two Engineers.
  defp end_on_other_tool(card, module) do
    case Enum.find(modules() -- [module], & &1.running?(card)) do
      nil -> :ok
      other -> other.end_session(card)
    end
  end

  # shortcut: [sc-5e1a2c07] the tool of a Card is the tool that runs its Engineer, so a Card whose Engineer ended goes
  # back to the default tool; the upgrade path is conductor#159
  # The module of the tool that runs the Engineer of `card`; with none running, the default tool's module. With one
  # module only, it asks no tool.
  defp engineer(nil), do: default()

  defp engineer(card) do
    case modules() do
      [module] -> module
      modules -> Enum.find(modules, default(), & &1.running?(card))
    end
  end

  # The default module first, then each other module of the listed tools.
  defp modules, do: Enum.uniq([default() | Enum.sort(Map.values(tool_list()))])

  # A map, not a keyword list, so the config of an environment replaces the list and does not add to it.
  defp tool_list, do: Application.get_env(:conductor, :ai_session_tools, %{})

  defp default, do: Application.fetch_env!(:conductor, :ai_session)

  @doc """
  The first prompt of the Engineer of `card` (`<repo>#<n>`), `priv/prompts/engineer/first.md` with its Card, with no
  task of a check and no Epic: its start text after a `/clear` or a compaction holds it (conductor#81).
  """
  @spec first_prompt(String.t()) :: String.t()
  def first_prompt(card), do: first_prompt(card, [])

  # The first prompt of `card`; with lines in `enforced_rules`, the prompt of the checks follows it, one task for each
  # line; for a Card of an Epic, the Feature of the Epic comes last (conductor#201).
  defp first_prompt(card, enforced_rules, epic),
    do: first_prompt(card, enforced_rules) <> epic_prompt(card, epic)

  defp first_prompt(card, enforced_rules) do
    [_repo, number] = String.split(card, "#", parts: 2)
    first = Prompts.fill("engineer/first", card: card, number: number)

    case enforced_rules do
      [] ->
        first

      lines ->
        first <>
          "\n\n" <>
          Prompts.fill("engineer/enforced_rules",
            enforced_rules: Enum.map_join(lines, "\n", &("- [ ] " <> &1))
          )
    end
  end

  defp epic_prompt(_card, nil), do: ""

  defp epic_prompt(card, %{epic: epic, feature: feature}),
    do: "\n\n" <> Prompts.fill("engineer/epic", card: card, epic: epic, feature: feature)
end
