defmodule Conductor.Inputs.SessionStart do
  @moduledoc """
  The text that each TechLead session gets at its start (conductor#204; guides/architecture/card-lifecycle.md, "Run a
  Check again"): the prompt `priv/prompts/tech_lead/session_start.md`, which names the Command `run_check_again`, with
  the name of each Check that the TechLead can run again, read from the Check modules
  (`Conductor.Core.Facts.RunAgain.names/0`). So a new Check shows in the list with no edit of the prompt.

  The text also names the Command `restart_engineer` (conductor#212), with the models and the tools of the config
  (`Conductor.Inputs.EngineerChoice`). It names each Command as an MCP tool of the session, and no route of the API
  (conductor#311); `tool/1` gives the text of each tool.

  The prompt starts with the homework rule, then the slot `{{guide}}` (conductor#310): the communication style guide,
  `communication-style-guide.md` at master of dendral/guides, which this module reads through the GitHost at each
  start. The TechLead runs in its own folder, not in a clone of a repo, so no project hook gives it the guide. When the
  GitHost does not answer, or when the guide would make the text reach 9,500 characters, one line that names the
  guide and its repo takes its place: Claude Code keeps a hook's output up to 10,000 characters only.

  `reminder/0` is the short text that each line of the Owner gets, from `priv/prompts/tech_lead/reminder.md`.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Inputs.EngineerChoice
  alias Conductor.Prompts

  @guides_repo "guides"
  @guide "communication-style-guide.md"
  @limit 9_500
  @wait 1_000

  @doc """
  The text of the MCP tool `name` that a session reads (conductor#311): the prompt `priv/prompts/tools/<name>.md`. Its
  name is the name of a tool of `Conductor.Inputs.API.Tools`, never text of a request.
  """
  @spec tool(String.t()) :: String.t()
  def tool(name), do: Prompts.fill("tools/" <> name, [])

  @doc "The text of the start of a TechLead session."
  @spec text() :: String.t()
  def text do
    full = fill(guide())
    if String.length(full) < @limit, do: full, else: fill(no_guide())
  end

  @doc """
  The reminder that each line of the Owner in the TechLead's chat gets as context (conductor#310): the detail levels of
  the communication style guide, from the prompt `priv/prompts/tech_lead/reminder.md`.
  """
  @spec reminder() :: String.t()
  def reminder, do: Prompts.fill("tech_lead/reminder", [])

  defp fill(guide),
    do:
      Prompts.fill("tech_lead/session_start",
        guide: guide,
        checks: Enum.map_join(RunAgain.names(), "\n", &("- `" <> &1 <> "`")),
        models: names(EngineerChoice.models()),
        tools: names(EngineerChoice.tools())
      )

  # The hook script waits a few seconds for the API, so the read of the guide waits `@wait` ms at most.
  defp guide do
    task = Task.async(&read_guide/0)

    case Task.yield(task, @wait) || Task.shutdown(task, :brutal_kill) do
      {:ok, text} -> text
      _late -> no_guide()
    end
  end

  # The Gitea Adapter raises when Gitea does not answer; the start text then holds the line that names the guide.
  defp read_guide do
    case GitHost.file(@guides_repo, "master", @guide) do
      {:ok, %{text: text}} when text != "" -> String.trim(text)
      _none -> no_guide()
    end
  rescue
    _error -> no_guide()
  catch
    :exit, _reason -> no_guide()
  end

  defp no_guide,
    do:
      "Conductor could not give you the communication style guide at this start. Read `#{@guide}` at master of " <>
        "dendral/#{@guides_repo} before your first reply, and follow it in each reply."

  defp names(names), do: Enum.map_join(names, ", ", &("`" <> &1 <> "`"))
end
