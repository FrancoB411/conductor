defmodule Conductor.Inputs.API.QueryRoute do
  @moduledoc """
  The route of each Query of the API: `GET /api/queries/<name>`. Each name has its own clause, which names its Query
  module, so no text of a request becomes a module or an atom. A name with no Query answers 404 and names it.
  """

  alias Conductor.Inputs.API.Queries
  alias Conductor.Inputs.API.Reply

  @doc false
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc "Runs the Query that the path names with the proved Scope, and answers its result, 403, 404, 422 or 503."
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(%{path_params: %{"name" => "who_am_i"}} = conn, _opts),
    do: answer(conn, Queries.WhoAmI.run(conn.assigns.scope), "who_am_i")

  def call(%{path_params: %{"name" => "tech_lead_token"}} = conn, _opts),
    do: answer(conn, Queries.TechLeadToken.run(conn.assigns.scope), "read_tech_lead_token")

  def call(%{path_params: %{"name" => "to_do"}} = conn, _opts),
    do: answer(conn, Queries.ToDo.run(conn.assigns.scope), "read_to_do")

  def call(%{path_params: %{"name" => "refactor_list"}} = conn, _opts),
    do: answer(conn, Queries.RefactorList.run(conn.assigns.scope), "read_refactor_list")

  def call(%{path_params: %{"name" => "card"}, params: %{"card" => card}} = conn, _opts)
      when is_binary(card),
      do: answer(conn, Queries.Card.run(conn.assigns.scope, card), "read_card on #{card}")

  def call(%{path_params: %{"name" => "card"}} = conn, _opts),
    do: Reply.refuse(conn, 422, "the Query card needs the parameter card, as <repo>#<n>")

  def call(%{path_params: %{"name" => "action_log"}, params: %{"card" => card}} = conn, _opts)
      when is_binary(card),
      do:
        answer(
          conn,
          Queries.ActionLog.run(conn.assigns.scope, card),
          "read_action_log on #{card}"
        )

  def call(%{path_params: %{"name" => "action_log"}} = conn, _opts),
    do: Reply.refuse(conn, 422, "the query action_log needs the parameter card, as <repo>#<n>")

  def call(%{path_params: %{"name" => name}} = conn, _opts),
    do: Reply.refuse(conn, 404, "no Query named #{name}")

  defp answer(conn, {:ok, result}, _action), do: Reply.json(conn, 200, result)

  defp answer(conn, {:error, :unauthorized}, action),
    do: Reply.refuse(conn, 403, "the Role #{conn.assigns.scope.role} may not #{action}")

  defp answer(conn, {:error, reason}, action),
    do: Reply.refuse(conn, 503, "Conductor could not #{action}: #{inspect(reason)}")
end
