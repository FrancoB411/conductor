defmodule Conductor.Adapters.AISession.ClaudeCode.Settings do
  @moduledoc """
  Answers Claude Code's three one-time dialogs in its settings file (`~/.claude.json`) before ClaudeCode starts an
  Engineer, because nobody answers a dialog in an Engineer's session (docs/decisions/0010-engineer-folder-trust.md).

  It trusts the Engineer's clone (`projects.<dir>.hasTrustDialogAccepted`), and marks the "read outside the working
  directories" dialog seen (`hasSeenAutoModeOutsideReadPrompt`). The entry covers the clone only: Claude Code 2.1.302
  looks for trust from its folder up to the git root of that folder, and stops there, so a trusted folder above the
  clone does not count. The folder of the clone need not exist yet.

  It declines the offer "Teach auto mode about your environment?" with the answer "Don't show again"
  (`autoModeEnvSetup.dismissed`), so Claude Code scans no shell history and no other repo
  (docs/decisions/0025-decline-auto-mode-setup.md). Claude Code makes that offer once auto mode blocked 5 tool calls,
  and all the sessions of the Linux user add to one count.

  Each Engineer runs as its Card's Linux user (conductor#107), so it adds the three values to the file of that user,
  in its home, and keeps every other value. Each read and write takes the user that owns the file
  (`ClaudeCode.SessionUser`): the Card's user, or the Linux user of Conductor for the TechLead and for an Engineer that
  a copy before conductor#107 started. It writes the file only when a value is missing, through a temporary file and a
  rename, so a crash never leaves half a file. A new file gets mode 600: it holds the login of Claude Code once Claude
  Code writes it.

  The hooks of each session are in its tool policy settings (`ClaudeCode.PolicySettings`): they send each hook to the
  API, whose EngineerState Sensor keeps the state of the session (conductor#121). No hook writes a state file.

  **Bound:** one trust entry in `~/.claude.json` of each Card's home (guides/architecture/capacity.md). A Card whose
  Engineer a restart gave a model has a file in the Engineer folder, `<repo>-<n>.model`, of one line
  (`ClaudeCode.restart/3`, conductor#212). The Engineer folder still holds the files of
  the Engineers that a copy before conductor#107 started, and the hooks files and state lines that a copy before
  conductor#121 wrote: 2 for each Card, under 6 MB after 1,000 Card runs.

  **Remover:** the removal of the Card's Linux user deletes its home with these files. `forget_clone/2` deletes the
  trust entry of an Engineer of the Engineer folder with its clone. `ClaudeCode.stop/1` deletes the model file.
  conductor#273 removes the old files of the Engineer folder.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.SessionUser

  @doc """
  Trusts the clone `dir`, marks the read dialog seen and declines the offer of the environment scan in the settings file
  at `path`, unless the file has all three. `values` go into the file first, over its own values, and an object of
  both merges one level deep: the home of a Card's Linux user gets its login ids, its MCP servers and the onboarding
  seen this way (`ClaudeCode.Claude`). The user of
  `user` reads and writes the file.
  """
  @spec accept_dialogs(Path.t(), Path.t(), SessionUser.t(), map()) ::
          :ok | {:error, {:claude_settings, Path.t(), term()}}
  def accept_dialogs(path, dir, user, values) do
    with {:ok, settings, mode} <- read(path, user),
         {:ok, accepted} <- accepted(merge(settings, values), dir, path) do
      if accepted == settings, do: :ok, else: write(path, accepted, mode, user)
    end
  end

  # A value that is an object on both sides merges one level deep, so the file keeps its own MCP servers.
  defp merge(%{} = settings, values),
    do: Map.merge(settings, values, fn _key, old, new -> merge_value(old, new) end)

  defp merge(settings, _values), do: settings

  defp merge_value(%{} = old, %{} = new), do: Map.merge(old, new)
  defp merge_value(_old, new), do: new

  @doc """
  Removes the trust entry of the clone `dir` from the settings file at `path`, when the file has one (conductor#58).
  Every other value stays.
  """
  @spec forget_clone(Path.t(), Path.t()) :: :ok | {:error, {:claude_settings, Path.t(), term()}}
  def forget_clone(path, dir) do
    with {:ok, settings, mode} <- read(path) do
      case settings do
        %{"projects" => %{^dir => _entry} = projects} ->
          write(path, %{settings | "projects" => Map.delete(projects, dir)}, mode)

        _no_entry ->
          :ok
      end
    end
  end

  @doc """
  Writes `model` to the model file `path` of a Card, for each later start of its Engineer (conductor#212). nil keeps
  the file as it is.
  """
  @spec write_model(Path.t(), String.t() | nil) :: :ok | {:error, {Path.t(), term()}}
  def write_model(_path, nil), do: :ok

  # The path comes from the app's config and the Card's repo and number, never from a user.
  # sobelow_skip ["Traversal.FileModule"]
  def write_model(path, model) do
    with :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(path, model),
         do: :ok,
         else: ({:error, reason} -> {:error, {path, reason}})
  end

  @doc "The `claude` flags of the model in the model file `path`: none with no file."
  @spec model_flags(Path.t()) :: [String.t()]
  # The path comes from the app's config and the Card's repo and number, never from a user.
  # sobelow_skip ["Traversal.FileModule"]
  def model_flags(path) do
    case File.read(path) do
      {:ok, model} -> ["--model", String.trim(model)]
      {:error, _reason} -> []
    end
  end

  @doc "Deletes the model file `path`; a file that is not there is deleted already."
  @spec forget_model(Path.t()) :: :ok | {:error, {Path.t(), term()}}
  # The path comes from the app's config and the Card's repo and number, never from a user.
  # sobelow_skip ["Traversal.FileModule"]
  def forget_model(path) do
    case File.rm(path) do
      :ok -> :ok
      {:error, :enoent} -> :ok
      {:error, reason} -> {:error, {path, reason}}
    end
  end

  @doc """
  The JSON settings file at `path` and its mode; an empty object of mode 600 when the file does not exist. The
  session settings of the tool policy read their file with it too (`ClaudeCode.SessionSettings`). `user`
  reads the file; a file of a Card's Linux user has mode 600.
  """
  @spec read(Path.t(), SessionUser.t()) ::
          {:ok, term(), non_neg_integer()} | {:error, {:claude_settings, Path.t(), term()}}
  def read(path, user \\ :conductor) do
    with {:ok, text} <- SessionUser.read(user, path),
         {:ok, settings} <- Jason.decode(text),
         {:ok, mode} <- mode(path, user) do
      {:ok, settings, mode}
    else
      {:error, :enoent} -> {:ok, %{}, 0o600}
      {:error, reason} -> settings_error(path, reason)
    end
  end

  @doc """
  The command prefixes that the settings of a session allow with no prompt, read as `user` from the session's folder
  `dir`: each `Bash(<prefix>*)` or `Bash(<prefix>:*)` of `permissions.allow` in its `.claude/settings.json` and
  `.claude/settings.local.json`. The Stop hook of the TechLead refuses a reply that hands the Owner such a command
  (conductor#226). A file that is missing or not JSON allows nothing.
  """
  @spec allowed_commands(Path.t(), SessionUser.t()) :: [String.t()]
  def allowed_commands(dir, user) do
    for file <- ["settings.json", "settings.local.json"],
        {:ok, %{"permissions" => %{"allow" => [_ | _] = allow}}, _mode} <- [
          read(Path.join([dir, ".claude", file]), user)
        ],
        "Bash(" <> rule <- allow,
        prefix =
          rule
          |> String.trim_trailing(")")
          |> String.trim_trailing("*")
          |> String.trim_trailing(":"),
        prefix != "",
        uniq: true,
        do: prefix
  end

  # The path comes from the app's config, never from a Card or a user, so Sobelow's traversal finding does not apply.
  # sobelow_skip ["Traversal.FileModule"]
  defp mode(path, :conductor) do
    with {:ok, %File.Stat{mode: mode}} <- File.stat(path), do: {:ok, Bitwise.band(mode, 0o777)}
  end

  defp mode(_path, {:card, _card}), do: {:ok, 0o600}

  # A file, its `projects`, the clone's entry or its `autoModeEnvSetup` that is not a JSON object is not Claude Code's:
  # it stays as it is. The decline keeps the count of blocks in `autoModeEnvSetup`.
  defp accepted(%{} = settings, dir, path) do
    with %{} = projects <- Map.get(settings, "projects", %{}),
         %{} = project <- Map.get(projects, dir, %{}),
         %{} = env_setup <- Map.get(settings, "autoModeEnvSetup", %{}) do
      project = Map.put(project, "hasTrustDialogAccepted", true)

      {:ok,
       settings
       |> Map.put("projects", Map.put(projects, dir, project))
       |> Map.put("hasSeenAutoModeOutsideReadPrompt", true)
       |> Map.put("autoModeEnvSetup", Map.put(env_setup, "dismissed", true))}
    else
      _other -> settings_error(path, :not_a_settings_object)
    end
  end

  defp accepted(_settings, _dir, path), do: settings_error(path, :not_a_settings_object)

  @doc """
  Writes `settings` as JSON to `path` with `mode`, through a temporary file and a rename, so a crash never leaves half
  a file. `user` writes it, and makes its folder when it is not there.
  """
  @spec write(Path.t(), map(), non_neg_integer(), SessionUser.t()) ::
          :ok | {:error, {:claude_settings, Path.t(), term()}}
  def write(path, settings, mode, user \\ :conductor) do
    case SessionUser.write(user, path, Jason.encode_to_iodata!(settings, pretty: true), mode) do
      :ok -> :ok
      {:error, reason} -> settings_error(path, reason)
    end
  end

  defp settings_error(path, reason), do: {:error, {:claude_settings, path, reason}}
end
