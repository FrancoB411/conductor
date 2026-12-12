defmodule Conductor.Inputs.API.Tools do
  @moduledoc """
  The MCP tools of the API (conductor#311): each Command and Query that a Role sends through the API, with what it
  does and the arguments that it takes. `Conductor.Inputs.API.MCPRoute` lists them and runs them.

  The tools of the Commands come from the Command modules: each one that declares `tool` in its `use Conductor.Command`
  is a tool, read when this module compiles (`Conductor.CommandFiles`, docs/decisions/20261205170116). So a new
  Command shows to the TechLead with no edit of its prompt. The text of each tool, what it does and when to call it, is
  its prompt file `priv/prompts/tools/<name>.md`. The Commands `run_check_again`, `set_setting` and `offer_move` are
  Facts, not Command modules (docs/decisions/20261205192255; conductor#336, conductor#447), and the Queries are no Command modules either, so this module declares their
  tools. The Command `grant` and the Query `tech_lead_token` are no tools: one carries the Owner's own words, the
  other a token.

  `list/1` gives the tools of a Scope: each tool whose action the Authorizer allows the Scope's Role, on its own Card
  for an Engineer. Each call still
  asks the Authorizer with its object, as each route does (guides/architecture/boundary.md, rule 2).
  """

  use Conductor.CommandFiles, [:tools]

  alias Conductor.Authorizer
  alias Conductor.Inputs.SessionStart
  alias Conductor.Scope

  @typedoc "One tool: its name, the route that runs it, the Authorizer action and its arguments."
  @type tool :: %{
          name: String.t(),
          kind: :command | :query,
          action: atom(),
          args: keyword(String.t()),
          optional: keyword(String.t())
        }

  @card "the Card, as <repo>#<n>"

  @declared [
    %{
      name: "run_check_again",
      kind: :command,
      action: :run_check_again,
      args: [card: @card, check: "the name of the Check, such as CodeReviewPassed"],
      optional: []
    },
    %{
      name: "set_setting",
      kind: :command,
      action: :set_setting,
      args: [
        setting: "the name of the Setting, such as max_running_cards",
        value: "the new value, a whole number, as the Owner's grant names it"
      ],
      optional: []
    },
    %{
      name: "offer_move",
      kind: :command,
      action: :offer_move,
      args: [cards: "the Cards to move into Build, as <repo>#<n>, split by commas"],
      optional: []
    },
    %{
      name: "action_log",
      kind: :query,
      action: :read_action_log,
      args: [card: @card],
      optional: []
    },
    %{
      name: "ci_log",
      kind: :query,
      action: :read_ci_log,
      args: [card: @card],
      optional: []
    },
    %{
      name: "card",
      kind: :query,
      action: :read_card,
      args: [card: @card],
      optional: []
    },
    %{
      name: "to_do",
      kind: :query,
      action: :read_to_do,
      args: [],
      optional: []
    },
    %{
      name: "refactor_list",
      kind: :query,
      action: :read_refactor_list,
      args: [],
      optional: []
    },
    %{
      name: "punch_list",
      kind: :query,
      action: :read_punch_list,
      args: [],
      optional: []
    },
    %{
      name: "measures",
      kind: :query,
      action: :read_measures,
      args: [],
      optional: [
        period:
          "the day, as 2026-12-06, or the ISO week, as 2026-W49; the newest week when left out"
      ]
    },
    %{
      name: "who_am_i",
      kind: :query,
      action: :who_am_i,
      args: [],
      optional: []
    }
  ]

  @tools Enum.map(@command_tools, fn {name, tool} ->
           %{
             name: Atom.to_string(name),
             kind: :command,
             action: name,
             args: Keyword.get(tool, :args, []),
             optional: Keyword.get(tool, :optional, [])
           }
         end) ++ @declared

  @doc """
  The tools of `scope`: each one whose action the Authorizer allows its Role, on the Card of an Engineer's Scope
  (conductor#341). So an Engineer lists the tools of its own Card, such as `ci_log`; the other Roles name no Card.
  """
  @spec list(Scope.t()) :: [tool()]
  def list(%Scope{} = scope),
    do: Enum.filter(@tools, &(Authorizer.authorize(scope, &1.action, scope.card) == :ok))

  @doc "The tool of `scope` named `name`, or nil: a name of no tool, or of one that the Role may not call."
  @spec find(Scope.t(), String.t()) :: tool() | nil
  def find(%Scope{} = scope, name), do: Enum.find(list(scope), &(&1.name == name))

  @doc """
  The MCP form of `tool`: its name, its description and the JSON Schema of its arguments. The description is the prompt
  `priv/prompts/tools/<name>.md`, as each text that a session reads is a prompt (docs/decisions/0008-prompts-in-one-folder.md).
  """
  @spec mcp(tool()) :: map()
  def mcp(tool) do
    properties =
      Map.new(tool.args ++ tool.optional, fn {arg, text} ->
        {Atom.to_string(arg), %{"type" => "string", "description" => text}}
      end)

    %{
      "name" => tool.name,
      "description" => SessionStart.tool(tool.name),
      "inputSchema" => %{
        "type" => "object",
        "properties" => properties,
        "required" => Enum.map(tool.args, fn {arg, _text} -> Atom.to_string(arg) end),
        "additionalProperties" => false
      }
    }
  end
end
