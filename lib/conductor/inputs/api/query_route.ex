defmodule Conductor.Inputs.API.QueryRoute do
  @moduledoc """
  The route of each Query of the API: `GET /api/queries/<name>`. Each name has its own clause, which names its Query
  module, so no text of a request becomes a module or an atom; the Queries of the caller's own session have theirs in
  `API.OwnQueries`. A name with no Query answers 404 and names it.
  """

  alias Conductor.Inputs.API.OwnQueries
  alias Conductor.Inputs.API.Queries
  alias Conductor.Inputs.API.Queries.Card
  alias Conductor.Inputs.API.Queries.Performance
  alias Conductor.Inputs.API.Reply
  alias Conductor.Scope

  @doc false
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc "Runs the Query that the path names with the proved Scope, and answers its result, 403, 404, 422 or 503."
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(conn, _opts), do: Reply.run(conn, &run/3)

  @doc """
  The answer of the Query `name` with `params` for `scope`: the REST route sends it, and the MCP route sends it as the
  result of a tool (`Conductor.Inputs.API.MCPRoute`, conductor#311).
  """
  @spec run(Scope.t(), String.t(), map()) :: Reply.answer()
  def run(scope, "refactor_list", _params),
    do: answer(scope, Performance.refactor_list(scope), "read_refactor_list")

  def run(scope, "punch_list", _params),
    do: answer(scope, Performance.punch_list(scope), "read_punch_list")

  def run(scope, "measures", params) do
    period = if is_binary(params["period"]), do: params["period"]
    answer(scope, Performance.measures(scope, period), "read_measures")
  end

  def run(scope, "card", %{"card" => card}) when is_binary(card),
    do: answer(scope, Card.run(scope, card), "read_card on #{card}")

  def run(_scope, "card", _params),
    do: Reply.refusal(422, "the Query card needs the parameter card, as <repo>#<n>")

  def run(scope, "action_log", %{"card" => card}) when is_binary(card),
    do: answer(scope, Queries.ActionLog.run(scope, card), "read_action_log on #{card}")

  def run(_scope, "action_log", _params),
    do: Reply.refusal(422, "the query action_log needs the parameter card, as <repo>#<n>")

  def run(scope, "ci_log", %{"card" => card}) when is_binary(card),
    do: answer(scope, Card.ci_log(scope, card), "read_ci_log on #{card}")

  def run(_scope, "ci_log", _params),
    do: Reply.refusal(422, "the Query ci_log needs the parameter card, as <repo>#<n>")

  # The Queries of the caller's own session, which take no parameter (`API.OwnQueries`), then 404.
  def run(scope, name, _params) do
    case OwnQueries.run(scope, name) do
      {result, action} -> answer(scope, result, action)
      :none -> Reply.refusal(404, "no Query named #{name}")
    end
  end

  defp answer(_scope, {:ok, result}, _action), do: {200, result}

  defp answer(scope, {:error, :unauthorized}, action),
    do: Reply.refusal(403, "the Role #{scope.role} may not #{action}")

  defp answer(_scope, {:error, reason}, action),
    do: Reply.refusal(503, "Conductor could not #{action}: #{inspect(reason)}")
end
