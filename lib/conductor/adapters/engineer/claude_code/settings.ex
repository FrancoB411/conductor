defmodule Conductor.Adapters.Engineer.ClaudeCode.Settings do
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

  The Engineers run as the Linux user of Conductor, so it adds the three values to that user's file and keeps every
  other value. It writes the file only when a value is missing, through a temporary file and a rename, so a crash
  never leaves half a file. A new file gets mode 600: it holds the login of Claude Code once Claude Code writes it.
  """

  @doc """
  Trusts the clone `dir`, marks the read dialog seen and declines the offer of the environment scan in the settings file
  at `path`, unless the file has all three.
  """
  @spec accept_dialogs(Path.t(), Path.t()) :: :ok | {:error, {:claude_settings, Path.t(), term()}}
  def accept_dialogs(path, dir) do
    with {:ok, settings, mode} <- read(path),
         {:ok, accepted} <- accepted(settings, dir, path) do
      if accepted == settings, do: :ok, else: write(path, accepted, mode)
    end
  end

  @doc """
  The JSON settings file at `path` and its mode; an empty object of mode 600 when the file does not exist. The
  session settings of the tool policy read their file with it too (`ClaudeCode.SessionSettings`).
  """
  @spec read(Path.t()) ::
          {:ok, term(), non_neg_integer()} | {:error, {:claude_settings, Path.t(), term()}}
  # The path comes from the app's config, never from a Card or a user, so Sobelow's traversal finding does not apply.
  # sobelow_skip ["Traversal.FileModule"]
  def read(path) do
    with {:ok, text} <- File.read(path),
         {:ok, settings} <- Jason.decode(text),
         {:ok, %File.Stat{mode: mode}} <- File.stat(path) do
      {:ok, settings, Bitwise.band(mode, 0o777)}
    else
      {:error, :enoent} -> {:ok, %{}, 0o600}
      {:error, reason} -> settings_error(path, reason)
    end
  end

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
  a file.
  """
  @spec write(Path.t(), map(), non_neg_integer()) ::
          :ok | {:error, {:claude_settings, Path.t(), term()}}
  # sobelow_skip ["Traversal.FileModule"]
  def write(path, settings, mode) do
    temporary = path <> ".conductor"

    with :ok <- File.write(temporary, Jason.encode_to_iodata!(settings, pretty: true)),
         :ok <- File.chmod(temporary, mode),
         :ok <- File.rename(temporary, path) do
      :ok
    else
      {:error, reason} -> settings_error(path, reason)
    end
  end

  defp settings_error(path, reason), do: {:error, {:claude_settings, path, reason}}
end
