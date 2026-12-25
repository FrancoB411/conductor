defmodule Conductor.Inputs.OutputScan do
  @moduledoc """
  The scan of a session's reply and tool output (conductor#226), with what the rules of `Conductor.Core.ReplyScan`
  need from outside Core: the session paths of the config (`session_paths`: the home folder of the Linux user that
  runs the sessions), the command prefixes that the settings of the TechLead's session allow, which the AI Session
  Adapter reads, and the file of each item of a TechLead's `Checked:` line, which the GitHost reads at master
  (conductor#310). The API boundary may not call the Adapters, so this module is its one way to them.

  The hook script waits a few seconds for the API, so the reads of the cited files run side by side and wait `@wait`
  ms at most. A file that the GitHost does not give in time, or at all, is not read, and its items pass: the scan
  refuses an item only for what the GitHost answered.
  """

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost
  alias Conductor.Core.ReplyScan
  alias Conductor.Scope

  @wait 1_000

  @doc """
  Why the hook refuses `reply`, the last message of a turn of the session of `scope`: the reason and the rules that it
  breaks; nil to let it reach the Owner.
  """
  @spec stop(Scope.t(), String.t()) :: ReplyScan.found() | nil
  def stop(%Scope{role: :tech_lead}, reply),
    do:
      ReplyScan.stop(
        reply,
        :tech_lead,
        session_paths(),
        AISession.allowed_commands(:tech_lead),
        files(ReplyScan.cited(reply, :tech_lead))
      )

  def stop(%Scope{role: role}, reply), do: ReplyScan.stop(reply, role, session_paths(), [])

  @doc """
  Why the session must not show the tool output `text` to the Owner: the reason and the forms that it holds; nil for a
  clean output.
  """
  @spec tool_output(String.t()) :: ReplyScan.found() | nil
  def tool_output(text), do: ReplyScan.tool_output(text, session_paths())

  # The text of each cited file at master: nil for no file of a repo, and no key for a file that was not read.
  defp files(cited) do
    files = Map.new(cited, fn file -> {Task.async(fn -> read(file) end), file} end)

    files
    |> Map.keys()
    |> Task.yield_many(timeout: @wait, on_timeout: :kill_task)
    |> Enum.flat_map(fn
      {task, {:ok, {:ok, text}}} -> [{files[task], text}]
      _unread -> []
    end)
    |> Map.new()
  end

  # The Gitea Adapter raises when Gitea does not answer.
  defp read({repo, path}) do
    case GitHost.file(repo, "master", path) do
      {:ok, %{commit: nil}} -> {:ok, nil}
      {:ok, %{text: text}} -> {:ok, text}
      error -> error
    end
  rescue
    error -> {:error, error}
  end

  defp session_paths, do: Application.fetch_env!(:conductor, __MODULE__)[:session_paths]
end
