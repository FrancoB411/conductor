defmodule Conductor.Inputs.SessionStart do
  @moduledoc """
  The text that each TechLead session gets at its start (conductor#204; guides/architecture/card-lifecycle.md, "Run a
  Check again"): the prompt `priv/prompts/tech_lead/session_start.md`, which names the Command `run_check_again`, with
  the name of each Check that the TechLead can run again, read from the Check modules
  (`Conductor.Core.Facts.RunAgain.names/0`). So a new Check shows in the list with no edit of the prompt.
  """

  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Prompts

  @doc "The text of the start of a TechLead session."
  @spec text() :: String.t()
  def text,
    do:
      Prompts.fill("tech_lead/session_start",
        checks: Enum.map_join(RunAgain.names(), "\n", &("- `" <> &1 <> "`"))
      )
end
