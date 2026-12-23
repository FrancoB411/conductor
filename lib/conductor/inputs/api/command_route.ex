defmodule Conductor.Inputs.API.CommandRoute do
  @moduledoc """
  The route of each Command of the API: `POST /api/commands/<name>`, with the Card in the body. The route asks the
  Authorizer with the proved Scope (403), then the EventBus hands the Command to ObanUniqueJob, the only path out to
  the OutsideWorld (guides/architecture/boundary.md, rule 5). The job runs it with the system Scope, as it runs each
  Command.

  The Reason of the Command names the Role of the person who asked (conductor#59). It answers 202 when ObanUniqueJob
  keeps the Command, and 409 when ObanUniqueJob drops it as a repeat of a kept one,
  so a request that did nothing never gets 200. Each name has its own clause; a name with no Command answers 404.

  The Command `run_check_again` (`{"card": ..., "check": ...}`, conductor#204) runs one Check of a Card again: its
  route is `Conductor.Inputs.API.CheckAgainRoute`.

  The Command `restart_engineer` (`{"card": ..., "model": ..., "tool": ...}`, conductor#212) restarts the Engineer of
  one Card, and may swap its model or its tool; `model` and `tool` may be left out. The route refuses a Card that is in
  neither Build nor Review (409), since only those Cards have an Engineer, and a model or a tool that the config does
  not list (422, with the listed values, `Conductor.Inputs.EngineerChoice`). The Engineer limit bounds every start
  (conductor#672): while the limit is full, the route refuses a restart of a Card whose Engineer does not run (409), and
  the reply names the Card's place in the Build queue, which starts its Engineer in its turn. A restart of a running
  Engineer ends one session and starts one, so it runs at a full limit too. The fingerprint holds the time of the
  Clock, so each request restarts once, and a second request in the same second gets 409.

  The route puts the Card text and the Epic of the Card from the StateKeeper into `start_engineer` and
  `restart_engineer` (`StateKeeper.with_card_text/1`, conductor#526), so the Command reads no Card and no milestone
  from the GitHost.

  The Command `restart_tech_lead` (`{"handoff": ..., "model": ..., "tool": ...}`, conductor#291) restarts the
  TechLead from its hand-off, and may swap its model or its tool; each parameter may be left out. The route refuses a
  model or a tool that the config does not list (422), as for `restart_engineer`. The fingerprint holds the time of
  the Clock, so each request restarts once, and a second request in the same second gets 409.

  The Command `put_in_draft` (`{"card": ...}`, conductor#311) adds a Card that is on no column of the Board to Draft.
  The fingerprint holds the time of the Clock (conductor#714), so each request runs, however often Conductor put the
  Card in Draft before, and a second request in the same second gets 409.

  The Commands `link_blocker` and `unlink_blocker` (`{"card": ..., "blocker": ...}`, conductor#338) make a Card wait
  on another Card, and end that wait. The fingerprint holds the blocker and the time of the Clock, so a link after an
  unlink of the same pair runs, and a second request in the same second gets 409.

  `run/3` gives the answer of each Command as its status and body, and `call/2` sends it; the MCP route sends the same
  answer as the result of a tool (`Conductor.Inputs.API.MCPRoute`, conductor#311).

  The Command `grant`, the Owner's grant line, and the Commands `move_into_build`, `approve_merge` and `set_setting`,
  which the TechLead sends on the Owner's grant, have their own route (`Conductor.Inputs.API.GrantRoute`).
  """

  alias Conductor.Authorizer
  alias Conductor.Core.CommandPicker
  alias Conductor.Inputs.API.CheckAgainRoute
  alias Conductor.Inputs.API.GrantRoute
  alias Conductor.Inputs.API.Reply
  alias Conductor.Inputs.EngineerChoice
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  # The columns where an Engineer works, from the one column list of the CommandPicker (conductor#587).
  @live CommandPicker.columns(:build, :review)

  @doc false
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc "Authorizes the Command that the path names, and hands it to ObanUniqueJob; or refuses it."
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(conn, _opts), do: Reply.run(conn, &run/3)

  @doc """
  The answer of the Command `name` with `params` for `scope`: the REST route sends it, and the MCP route sends it as
  the result of a tool (`Conductor.Inputs.API.MCPRoute`, conductor#311).
  """
  @spec run(Scope.t(), binary(), map()) :: Reply.answer()
  def run(scope, "start_engineer", params), do: command(scope, :start_engineer, params)
  def run(scope, "put_in_draft", params), do: command(scope, :put_in_draft, params)
  def run(scope, "link_blocker", params), do: blocker_command(scope, :link_blocker, params)
  def run(scope, "unlink_blocker", params), do: blocker_command(scope, :unlink_blocker, params)
  def run(scope, "move_into_build", params), do: GrantRoute.run(scope, "move_into_build", params)
  def run(scope, "approve_merge", params), do: GrantRoute.run(scope, "approve_merge", params)
  def run(scope, "restart_engineer", params), do: restart_engineer(scope, params)
  def run(scope, "restart_tech_lead", params), do: restart_tech_lead(scope, params)
  def run(scope, "run_check_again", params), do: CheckAgainRoute.run(scope, params)
  def run(scope, "set_setting", params), do: GrantRoute.run(scope, "set_setting", params)

  def run(scope, "grant", params), do: GrantRoute.run(scope, "grant", params)

  def run(_scope, name, _params), do: Reply.refusal(404, "no Command named #{name}")

  defp restart_engineer(scope, %{"card" => card} = params) when is_binary(card) do
    case keep_restart(scope, card, params["model"], params["tool"]) do
      :ok -> {202, %{kept: :restart_engineer, card: card}}
      :not_names -> restart_engineer(scope, nil)
      refused -> refuse_restart(scope, card, refused)
    end
  end

  defp restart_engineer(_scope, _params),
    do:
      Reply.refusal(
        422,
        "the Command restart_engineer needs the parameter card, as <repo>#<n>, " <>
          "and takes model and tool, as names"
      )

  defp refuse_restart(scope, card, {:error, :unauthorized}),
    do:
      Reply.refusal(
        403,
        "the Role #{scope.role} may not restart_engineer on #{card}"
      )

  defp refuse_restart(_scope, card, {:error, :no_engineer}),
    do: Reply.refusal(409, "#{card} is in neither Build nor Review, so it has no Engineer")

  defp refuse_restart(_scope, card, :dropped),
    do: Reply.refusal(409, "a restart_engineer of #{card} is kept already in this second")

  defp refuse_restart(_scope, card, {:error, {:full, limit, place}}),
    do:
      Reply.refusal(
        409,
        "the Engineer limit of #{limit} is full, and no Engineer of #{card} runs: " <>
          waits(card, place)
      )

  defp refuse_restart(_scope, card, {:error, :unread}),
    do:
      Reply.refusal(
        503,
        "Conductor could not count the running Engineers, so it restarts no Engineer of #{card}; try again"
      )

  defp refuse_restart(_scope, _card, {:error, reason}), do: Reply.refusal(422, reason)

  defp waits(card, nil),
    do: "#{card} waits in no Build queue, so send restart_engineer again when an Engineer ends"

  defp waits(card, place),
    do:
      "#{card} waits in the Build queue at place #{place}, and Conductor starts its Engineer in its turn"

  # The Engineer limit bounds every start (conductor#672): a restart of a Card with no running Engineer waits for a
  # free slot.
  defp room(card) do
    case StateKeeper.restart_room(card) do
      :ok -> :ok
      :error -> {:error, :unread}
      full -> {:error, full}
    end
  end

  # Checks the request in order, then hands the Command to ObanUniqueJob, with the time of the request in its
  # fingerprint.
  defp keep_restart(scope, card, model, tool) do
    with true <- name?(model) and name?(tool),
         :ok <- Authorizer.authorize(scope, :restart_engineer, card),
         :ok <- has_engineer(card),
         :ok <- EngineerChoice.check(model, tool),
         :ok <- room(card) do
      EventBus.hand(
        StateKeeper.with_card_text(%{
          command: :restart_engineer,
          card: card,
          model: model,
          tool: tool,
          fingerprint: "#{card}:restart_engineer:#{StateKeeper.now()}"
        }),
        %{role: scope.role}
      )
    else
      false -> :not_names
      error -> error
    end
  end

  defp name?(value), do: is_nil(value) or is_binary(value)

  defp restart_tech_lead(scope, params) do
    case keep_tech_lead_restart(scope, params["handoff"], params["model"], params["tool"]) do
      {:ok, handoff} ->
        {202, %{kept: :restart_tech_lead, handoff: handoff}}

      :not_names ->
        Reply.refusal(
          422,
          "the Command restart_tech_lead takes handoff, the path of a hand-off, and model and tool, as names"
        )

      {:error, :unauthorized} ->
        Reply.refusal(403, "the Role #{scope.role} may not restart_tech_lead")

      :dropped ->
        Reply.refusal(409, "a restart_tech_lead is kept already in this second")

      {:error, reason} ->
        Reply.refusal(422, reason)
    end
  end

  # Checks the request in order, then hands the Command to ObanUniqueJob, with the time of the request in its
  # fingerprint (conductor#291).
  defp keep_tech_lead_restart(scope, handoff, model, tool) do
    with true <- name?(handoff) and name?(model) and name?(tool),
         :ok <- Authorizer.authorize(scope, :restart_tech_lead),
         :ok <- EngineerChoice.check(model, tool),
         :ok <-
           EventBus.hand(
             %{
               command: :restart_tech_lead,
               card: "tech-lead",
               handoff: handoff,
               model: model,
               tool: tool,
               fingerprint: "tech-lead:restart_tech_lead:#{StateKeeper.now()}"
             },
             %{role: scope.role}
           ) do
      {:ok, handoff}
    else
      false -> :not_names
      other -> other
    end
  end

  defp has_engineer(card),
    do: if(StateKeeper.column(card) in @live, do: :ok, else: {:error, :no_engineer})

  # The fingerprint holds the time of the Clock (conductor#714): a Card that left the Board goes back to Draft.
  defp command(scope, :put_in_draft, %{"card" => card}) when is_binary(card),
    do:
      keep(
        scope,
        %{
          command: :put_in_draft,
          card: card,
          fingerprint: "#{card}:put_in_draft:#{StateKeeper.now()}"
        },
        "a put_in_draft of #{card} is kept already in this second"
      )

  # The fingerprint is the one of ADR 0005, item 2: a second start of the same Card is dropped.
  # A start of an Engineer holds the Card text and the Epic of its Card (conductor#526).
  defp command(scope, :start_engineer, %{"card" => card}) when is_binary(card),
    do:
      keep(
        scope,
        StateKeeper.with_card_text(%{
          command: :start_engineer,
          card: card,
          fingerprint: "#{card}:start_engineer"
        }),
        "a start_engineer of #{card} is kept already, so ObanUniqueJob dropped this one"
      )

  defp command(_scope, name, _params),
    do: Reply.refusal(422, "the Command #{name} needs the parameter card, as <repo>#<n>")

  # The fingerprint holds the blocker and the time of the Clock (conductor#338): a link after an unlink of the same pair
  # runs.
  defp blocker_command(scope, name, %{"card" => card, "blocker" => blocker})
       when is_binary(card) and is_binary(blocker),
       do:
         keep(
           scope,
           %{
             command: name,
             card: card,
             blocker: blocker,
             fingerprint: "#{card}:#{name}:#{blocker}:#{StateKeeper.now()}"
           },
           "a #{name} of #{card} on #{blocker} is kept already in this second"
         )

  defp blocker_command(_scope, name, _params),
    do:
      Reply.refusal(
        422,
        "the Command #{name} needs the parameters card and blocker, each as <repo>#<n>"
      )

  # Asks the Authorizer, then hands `command` to ObanUniqueJob; `repeat` says why ObanUniqueJob dropped it.
  defp keep(scope, %{command: name, card: card} = command, repeat) do
    with :ok <- Authorizer.authorize(scope, name, card),
         :ok <- EventBus.hand(command, %{role: scope.role}) do
      {202, %{kept: name, card: card}}
    else
      {:error, :unauthorized} ->
        Reply.refusal(403, "the Role #{scope.role} may not #{name} on #{card}")

      :dropped ->
        Reply.refusal(409, repeat)
    end
  end
end
