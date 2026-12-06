defmodule Conductor.Inputs.API.ToolCall do
  @moduledoc """
  Builds the tool call that the tool policy judges (`Conductor.Authorizer.ToolPolicy`) from the input of a PreToolUse
  hook (guides/architecture/tool-policy.md, section 1):

  - the Card that a call of the Gitea tools names, and that Card's labels, by name and by id, from the StateKeeper: the
    Gitea tools name a label by its id (conductor#126);
  - for a file tool's call of an Engineer (Read, Edit, Write, MultiEdit, NotebookEdit), the file facts of its path
    (conductor#126): inside the Card's clone, ignored by git there, and a locked file that the Card's Implementation
    Plan does not name (`Conductor.Inputs.Sensors.EngineerFiles`).
  """

  alias Conductor.Inputs.Sensors.EngineerFiles
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @file_tools ["Read", "Edit", "Write", "MultiEdit", "NotebookEdit"]

  @doc "The tool call of `tool` with `input`, a call of the session of `scope`."
  @spec of(Scope.t(), String.t(), map()) :: map()
  def of(%Scope{} = scope, tool, input) do
    card = card(input)
    fact = card && StateKeeper.card(card)

    %{
      tool: tool,
      input: input,
      card: card,
      labels: if(fact, do: fact.labels, else: []),
      label_ids: if(fact, do: fact.label_ids, else: %{}),
      file: file(scope, tool, input)
    }
  end

  @doc "The command of `call`, as the use of a grant records it: a Bash call's line, or the tool and its input."
  @spec command(map()) :: String.t()
  def command(%{tool: "Bash", input: %{"command" => command}}), do: command

  def command(%{tool: tool, input: input}), do: "#{tool} #{Jason.encode!(input)}"

  # The Card that a tool call of the Gitea tools names: its repo and its issue number.
  defp card(%{"repo" => repo, "issue_number" => number}) when is_binary(repo),
    do: "#{repo}##{number}"

  defp card(_input), do: nil

  # The file facts of a file tool's call of an Engineer; nil for any other call.
  defp file(%Scope{role: :engineer, card: card}, tool, input) when tool in @file_tools do
    case input["file_path"] || input["notebook_path"] do
      path when is_binary(path) ->
        EngineerFiles.file(card, path)

      _none ->
        nil
    end
  end

  defp file(_scope, _tool, _input), do: nil
end
