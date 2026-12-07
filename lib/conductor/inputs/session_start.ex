defmodule Conductor.Inputs.SessionStart do
  @moduledoc """
  The text that each TechLead session gets at its start (conductor#204; guides/architecture/card-lifecycle.md, "Run a
  Check again"): the prompt `priv/prompts/tech_lead/session_start.md`, which names the Command `run_check_again`, with
  the name of each Check that the TechLead can run again, read from the Check modules
  (`Conductor.Core.Facts.RunAgain.names/0`). So a new Check shows in the list with no edit of the prompt.

  The text also names the Command `restart_engineer` (conductor#212), with the models and the tools of the config
  (`Conductor.Inputs.EngineerChoice`). It names each Command as an MCP tool of the session, and no route of the API
  (conductor#311); `tool/1` gives the text of each tool.
  """

  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Inputs.EngineerChoice
  alias Conductor.Prompts

  @doc """
  The text of the MCP tool `name` that a session reads (conductor#311): the prompt `priv/prompts/tools/<name>.md`. Its
  name is the name of a tool of `Conductor.Inputs.API.Tools`, never text of a request.
  """
  @spec tool(String.t()) :: String.t()
  def tool(name), do: Prompts.fill("tools/" <> name, [])

  @doc "The text of the start of a TechLead session."
  @spec text() :: String.t()
  def text,
    do:
      Prompts.fill("tech_lead/session_start",
        checks: Enum.map_join(RunAgain.names(), "\n", &("- `" <> &1 <> "`")),
        models: names(EngineerChoice.models()),
        tools: names(EngineerChoice.tools())
      )

  defp names(names), do: Enum.map_join(names, ", ", &("`" <> &1 <> "`"))
end
