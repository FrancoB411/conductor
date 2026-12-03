defmodule Conductor.Inputs.API.CommandRoute do
  @moduledoc """
  The route of each Command of the API: `POST /api/commands/<name>`, with the Card in the body. The route asks the
  Authorizer with the proved Scope (403), then the EventBus hands the Command to ObanUniqueJob, the only path out to
  the OutsideWorld (guides/architecture/boundary.md, rule 5). The job runs it with the system Scope, as it runs each
  Command.

  It answers 202 when ObanUniqueJob keeps the Command, and 409 when ObanUniqueJob drops it as a repeat of a kept one,
  so a request that did nothing never gets 200. Each name has its own clause; a name with no Command answers 404.

  The Command `grant` is the Owner's grant line (`{"line": ...}`, conductor#72). It changes no OutsideWorld, so it
  does not wait in ObanUniqueJob: `Conductor.Inputs.API.Grants` records it at once, and the reply names the grant
  (201), the grants that a withdraw ended (200), or why the line names neither (422).
  """

  alias Conductor.Authorizer
  alias Conductor.Inputs.API.Grants
  alias Conductor.Inputs.API.Reply
  alias Conductor.Runtime.EventBus

  @doc false
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc "Authorizes the Command that the path names, and hands it to ObanUniqueJob; or refuses it."
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(%{path_params: %{"name" => "start_engineer"}} = conn, _opts),
    do: command(conn, :start_engineer)

  def call(%{path_params: %{"name" => "grant"}, params: %{"line" => line}} = conn, _opts)
      when is_binary(line),
      do: granted(conn, Grants.record(conn.assigns.scope, line, "terminal"))

  def call(%{path_params: %{"name" => "grant"}} = conn, _opts),
    do: Reply.refuse(conn, 422, "the Command grant needs the parameter line, the Owner's words")

  def call(%{path_params: %{"name" => name}} = conn, _opts),
    do: Reply.refuse(conn, 404, "no Command named #{name}")

  defp granted(conn, {:granted, grant}), do: Reply.json(conn, 201, %{granted: grant})
  defp granted(conn, {:withdrawn, ended}), do: Reply.json(conn, 200, %{withdrawn: ended})

  defp granted(conn, {:error, :unauthorized}),
    do: Reply.refuse(conn, 403, "the Role #{conn.assigns.scope.role} may not grant")

  defp granted(conn, {:error, reason}), do: Reply.refuse(conn, 422, reason)

  # The fingerprint is the one of ADR 0005, item 2: a second start of the same Card is dropped.
  defp command(%{params: %{"card" => card}} = conn, name) when is_binary(card) do
    scope = conn.assigns.scope

    with :ok <- Authorizer.authorize(scope, name, card),
         :ok <-
           EventBus.hand(%{command: name, card: card, fingerprint: "#{card}:#{name}"}) do
      Reply.json(conn, 202, %{kept: name, card: card})
    else
      {:error, :unauthorized} ->
        Reply.refuse(conn, 403, "the Role #{scope.role} may not #{name} on #{card}")

      :dropped ->
        Reply.refuse(
          conn,
          409,
          "a #{name} of #{card} is kept already, so ObanUniqueJob dropped this one"
        )
    end
  end

  defp command(conn, name),
    do: Reply.refuse(conn, 422, "the Command #{name} needs the parameter card, as <repo>#<n>")
end
