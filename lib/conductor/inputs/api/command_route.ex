defmodule Conductor.Inputs.API.CommandRoute do
  @moduledoc """
  The route of each Command of the API: `POST /api/commands/<name>`, with the Card in the body. The route asks the
  Authorizer with the proved Scope (403), then the EventBus hands the Command to ObanUniqueJob, the only path out to
  the OutsideWorld (guides/architecture/boundary.md, rule 5). The job runs it with the system Scope, as it runs each
  Command.

  The Reason of the Command names the Role of the person who asked (conductor#59). It answers 202 when ObanUniqueJob
  keeps the Command, and 409 when ObanUniqueJob drops it as a repeat of a kept one,
  so a request that did nothing never gets 200. Each name has its own clause; a name with no Command answers 404.

  The Command `run_check_again` (`{"card": ..., "check": ...}`, conductor#204) runs one Check of a Card again. It
  changes no OutsideWorld, so it does not wait in ObanUniqueJob either: the StateKeeper records it at once, as a Fact
  of the Card, with the time of the Clock, and the reply names the Check (202). The StateKeeper finds the Check by its
  name in the list of the Checks, so no text of a request becomes an atom: a name of no Check gets 422 with the list
  of names, and a Card that the StateKeeper holds no Facts of gets 404.

  The Command `restart_engineer` (`{"card": ..., "model": ..., "tool": ...}`, conductor#212) restarts the Engineer of
  one Card, and may swap its model or its tool; `model` and `tool` may be left out. The route refuses a Card that is in
  neither Build nor Review (409), since only those Cards have an Engineer, and a model or a tool that the config does
  not list (422, with the listed values, `Conductor.Inputs.EngineerChoice`). The fingerprint holds the time of the
  Clock, so each request restarts once, and a second request in the same second gets 409.

  The Command `restart_tech_lead` (`{"handoff": ..., "model": ..., "tool": ...}`, conductor#291) restarts the
  TechLead from its hand-off, and may swap its model or its tool; each parameter may be left out. The route refuses a
  model or a tool that the config does not list (422), as for `restart_engineer`. The fingerprint holds the time of
  the Clock, so each request restarts once, and a second request in the same second gets 409.

  The Command `put_in_draft` (`{"card": ...}`, conductor#311) adds a Card that is on no column of the Board to Draft,
  as `start_engineer` does its start: the fingerprint is the Card and the name, so a second request while one is kept
  gets 409.

  The Commands `link_blocker` and `unlink_blocker` (`{"card": ..., "blocker": ...}`, conductor#338) make a Card wait
  on another Card, and end that wait. The fingerprint holds the blocker and the time of the Clock, so a link after an
  unlink of the same pair runs, and a second request in the same second gets 409.

  The Command `move_into_build` (`{"card": ...}`, conductor#325) moves a Card into Build on the Owner's grant. The
  route reads the live grants of the caller's Account that name the Card, and the Authorizer allows the TechLead only
  with one. A refusal (403) names the line that the Owner writes to grant the move. When ObanUniqueJob keeps the
  Command (202), the route spends the grant, and the Reason of the Command names the Owner's line. The fingerprint
  holds the id of the grant, so each grant moves its Card once, and a later grant moves it again.

  `run/3` gives the answer of each Command as its status and body, and `call/2` sends it; the MCP route sends the same
  answer as the result of a tool (`Conductor.Inputs.API.MCPRoute`, conductor#311).

  The Command `set_setting` (`{"settings": {"max_running_cards": 2, ...}}`, conductor#203) saves runtime Settings, such
  as the Engineer limit: only the Owner may (403). It changes no OutsideWorld, so it does not wait in ObanUniqueJob:
  the StateKeeper saves the Settings at once, and each reader reads them at its next pass. The reply names all the
  Settings after the save (200), or one reason for each value that a Setting may not take, with nothing saved (422).

  The Command `grant` is the Owner's grant line (`{"line": ...}`, conductor#72). It changes no OutsideWorld, so it
  does not wait in ObanUniqueJob: `Conductor.Inputs.API.Grants` records it at once, and the reply names the grant
  (201), the grants that a withdraw ended (200), or why the line names neither (422).
  """

  alias Conductor.Authorizer
  alias Conductor.Inputs.API.Grants
  alias Conductor.Inputs.API.Reply
  alias Conductor.Inputs.EngineerChoice
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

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
  @spec run(Scope.t(), String.t(), map()) :: Reply.answer()
  def run(scope, "start_engineer", params), do: command(scope, :start_engineer, params)
  def run(scope, "put_in_draft", params), do: command(scope, :put_in_draft, params)
  def run(scope, "link_blocker", params), do: blocker_command(scope, :link_blocker, params)
  def run(scope, "unlink_blocker", params), do: blocker_command(scope, :unlink_blocker, params)
  def run(scope, "move_into_build", params), do: move_into_build(scope, params)
  def run(scope, "restart_engineer", params), do: restart_engineer(scope, params)
  def run(scope, "restart_tech_lead", params), do: restart_tech_lead(scope, params)
  def run(scope, "run_check_again", params), do: run_check_again(scope, params)
  def run(scope, "set_setting", params), do: set_setting(scope, params)

  def run(scope, "grant", %{"line" => line}) when is_binary(line),
    do: granted(scope, Grants.record(scope, line, "terminal"))

  def run(_scope, "grant", _params),
    do: Reply.refusal(422, "the Command grant needs the parameter line, the Owner's words")

  def run(_scope, name, _params), do: Reply.refusal(404, "no Command named #{name}")

  defp set_setting(scope, %{"settings" => %{} = changes}) do
    with :ok <- Authorizer.authorize(scope, :set_setting),
         {:ok, settings} <- StateKeeper.save_settings(changes) do
      {200, %{saved: settings}}
    else
      {:error, :unauthorized} ->
        Reply.refusal(
          403,
          "the Role #{scope.role} may not set_setting; only the Owner saves Settings"
        )

      {:error, {:invalid, reasons}} ->
        Reply.refusal(
          422,
          Enum.map_join(reasons, " ", fn {name, reason} -> "#{name}: #{reason}" end)
        )

      {:error, :save_failed} ->
        Reply.refusal(
          503,
          "the StateKeeper could not save the Settings; nothing changed, try again"
        )
    end
  end

  defp set_setting(_scope, _params),
    do:
      Reply.refusal(
        422,
        "the Command set_setting needs the parameter settings, a map of each Setting's name to its new value"
      )

  defp move_into_build(scope, %{"card" => card}) when is_binary(card) do
    case keep_move(scope, card, StateKeeper.now()) do
      :ok ->
        {202, %{kept: :move_into_build, card: card}}

      {:error, :unauthorized} ->
        Reply.refusal(
          403,
          "the Role #{scope.role} may not move_into_build on #{card} with no live grant: " <>
            ~s(the Owner writes "move #{card} into Build" in the TechLead chat to grant it)
        )

      :dropped ->
        Reply.refusal(
          409,
          "a move_into_build of #{card} is kept already, so ObanUniqueJob dropped this one"
        )
    end
  end

  defp move_into_build(_scope, _params),
    do: Reply.refusal(422, "the Command move_into_build needs the parameter card, as <repo>#<n>")

  # Asks the Authorizer with the Cards of the caller's live grants, hands the move to ObanUniqueJob with the Owner's
  # line for its Reason, and spends the grant of the Card. The grant's id in the fingerprint lets each grant move once.
  defp keep_move(scope, card, at) do
    live = Enum.filter(Grants.live(scope.account, at), &(&1.rule == "move_into_build"))
    grant = Enum.find(live, &(&1.card == card))

    {id, line} = if grant, do: {grant.id, grant.line}, else: {at, nil}
    move = %{command: :move_into_build, card: card, fingerprint: "#{card}:move_into_build:#{id}"}

    with :ok <-
           Authorizer.authorize(scope, :move_into_build, %{
             card: card,
             granted: Enum.map(live, & &1.card)
           }),
         :ok <- EventBus.hand(move, %{role: scope.role, line: line}) do
      spend(live, grant, at)
    end
  end

  # The Owner moves with no grant, so nothing is spent.
  defp spend(_live, nil, _at), do: :ok

  defp spend(live, grant, at) do
    call = %{card: grant.card, tool: "move_into_build", command: "move_into_build #{grant.card}"}
    _used = Grants.use(live, :move_into_build, call, at)
    :ok
  end

  defp run_check_again(scope, %{"card" => card, "check" => name})
       when is_binary(card) and is_binary(name) do
    with :ok <- Authorizer.authorize(scope, :run_check_again, card),
         :ok <- StateKeeper.run_again(card, name, StateKeeper.now()) do
      {202, %{ran_again: name, card: card}}
    else
      {:error, :unauthorized} ->
        Reply.refusal(403, "the Role #{scope.role} may not run_check_again on #{card}")

      {:error, {:unknown_check, names}} ->
        Reply.refusal(
          422,
          "no Check named #{name}; the Checks are " <> Enum.join(names, ", ")
        )

      {:error, :unknown_card} ->
        Reply.refusal(404, "Conductor holds no Facts of #{card}")
    end
  end

  defp run_check_again(_scope, _params),
    do:
      Reply.refusal(
        422,
        "the Command run_check_again needs the parameters card, as <repo>#<n>, and check, the name of a Check"
      )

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

  defp refuse_restart(_scope, _card, {:error, reason}), do: Reply.refusal(422, reason)

  # Checks the request in order, then hands the Command to ObanUniqueJob, with the time of the request in its
  # fingerprint.
  defp keep_restart(scope, card, model, tool) do
    with true <- name?(model) and name?(tool),
         :ok <- Authorizer.authorize(scope, :restart_engineer, card),
         :ok <- has_engineer(card),
         :ok <- EngineerChoice.check(model, tool) do
      EventBus.hand(
        %{
          command: :restart_engineer,
          card: card,
          model: model,
          tool: tool,
          fingerprint: "#{card}:restart_engineer:#{StateKeeper.now()}"
        },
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
    do: if(StateKeeper.column(card) in ["Build", "Review"], do: :ok, else: {:error, :no_engineer})

  defp granted(_scope, {:granted, grant}), do: {201, %{granted: grant}}
  defp granted(_scope, {:withdrawn, ended}), do: {200, %{withdrawn: ended}}

  defp granted(scope, {:error, :unauthorized}),
    do: Reply.refusal(403, "the Role #{scope.role} may not grant")

  defp granted(_scope, {:error, reason}), do: Reply.refusal(422, reason)

  # The fingerprint is the one of ADR 0005, item 2: a second start of the same Card is dropped.
  defp command(scope, name, %{"card" => card}) when is_binary(card),
    do:
      keep(
        scope,
        %{command: name, card: card, fingerprint: "#{card}:#{name}"},
        "a #{name} of #{card} is kept already, so ObanUniqueJob dropped this one"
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
