defmodule Conductor.Adapters.Engineer.ClaudeCode.Settings do
  @moduledoc """
  Accepts Claude Code's two one-time dialogs in its settings file (`~/.claude.json`) before ClaudeCode starts an
  Engineer, because nobody answers a dialog in an Engineer's session (docs/decisions/0009-engineer-folder-trust.md).

  It trusts the Engineer folder (`projects.<folder>.hasTrustDialogAccepted`), which covers every clone under it, and
  marks the "read outside the working directories" dialog seen (`hasSeenAutoModeOutsideReadPrompt`). The Engineers run
  as the Linux user of Conductor, so it adds the two values to that user's file and keeps every other value. It writes
  the file only when a value is missing, through a temporary file and a rename, so a crash never leaves half a file. A
  new file gets mode 600: it holds the login of Claude Code once Claude Code writes it.
  """

  @doc "Trusts `folder` and marks the read dialog seen in the settings file at `path`, unless the file has both."
  @spec accept_dialogs(Path.t(), Path.t()) :: :ok | {:error, {:claude_settings, Path.t(), term()}}
  def accept_dialogs(path, folder) do
    with {:ok, settings, mode} <- read_settings(path),
         {:ok, accepted} <- accepted(settings, folder, path) do
      if accepted == settings, do: :ok, else: write_settings(path, accepted, mode)
    end
  end

  # The path comes from the app's config, never from a Card or a user, so Sobelow's traversal finding does not apply.
  # sobelow_skip ["Traversal.FileModule"]
  defp read_settings(path) do
    with {:ok, text} <- File.read(path),
         {:ok, settings} <- Jason.decode(text),
         {:ok, %File.Stat{mode: mode}} <- File.stat(path) do
      {:ok, settings, Bitwise.band(mode, 0o777)}
    else
      {:error, :enoent} -> {:ok, %{}, 0o600}
      {:error, reason} -> settings_error(path, reason)
    end
  end

  # A file, its `projects` or the folder's entry that is not a JSON object is not Claude Code's: it stays as it is.
  defp accepted(%{} = settings, folder, path) do
    with %{} = projects <- Map.get(settings, "projects", %{}),
         %{} = project <- Map.get(projects, folder, %{}) do
      project = Map.put(project, "hasTrustDialogAccepted", true)

      {:ok,
       settings
       |> Map.put("projects", Map.put(projects, folder, project))
       |> Map.put("hasSeenAutoModeOutsideReadPrompt", true)}
    else
      _other -> settings_error(path, :not_a_settings_object)
    end
  end

  defp accepted(_settings, _folder, path), do: settings_error(path, :not_a_settings_object)

  # sobelow_skip ["Traversal.FileModule"]
  defp write_settings(path, settings, mode) do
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
