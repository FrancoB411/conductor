defmodule Conductor.Inputs.OutputScan do
  @moduledoc """
  The scan of a session's reply and tool output before the Owner sees them (conductor#226), with what the rules of
  `Conductor.Core.ReplyScan` need from outside Core: the session paths of the config (`session_paths`: the home folder
  of the Linux user that runs the sessions), and the command prefixes that the settings of the TechLead's session
  allow, which the AI Session Adapter reads. The API boundary may not call the Adapters, so this module is its one way
  to them.
  """

  alias Conductor.Adapters.AISession
  alias Conductor.Core.ReplyScan
  alias Conductor.Scope

  @doc """
  The reason to refuse `reply`, the last message of a turn of the session of `scope`; nil to let it reach the Owner.
  """
  @spec stop(Scope.t(), String.t()) :: String.t() | nil
  def stop(%Scope{role: :tech_lead} = scope, reply),
    do:
      ReplyScan.stop(
        reply,
        :tech_lead,
        session_paths(),
        AISession.allowed_commands(scope.account)
      )

  def stop(%Scope{role: role}, reply), do: ReplyScan.stop(reply, role, session_paths(), [])

  @doc "The reason that tells the session not to show the tool output `text` to the Owner; nil for a clean output."
  @spec tool_output(String.t()) :: String.t() | nil
  def tool_output(text), do: ReplyScan.tool_output(text, session_paths())

  defp session_paths, do: Application.fetch_env!(:conductor, __MODULE__)[:session_paths]
end
