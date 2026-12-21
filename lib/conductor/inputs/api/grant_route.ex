defmodule Conductor.Inputs.API.GrantRoute do
  @moduledoc """
  The routes of the Owner's grants (guides/architecture/tool-policy.md, section 4): the Command `grant`, with which the
  Owner grants, and the three Commands that the TechLead sends on a grant of the Owner, `move_into_build`,
  `approve_merge` and `set_setting`. `Conductor.Inputs.API.CommandRoute` hands each of them here.

  The Command `grant` is the Owner's grant line (`{"line": ...}`, conductor#72). It changes no OutsideWorld, so it
  does not wait in ObanUniqueJob: `Conductor.Inputs.API.Grants` records it at once, and the reply names the grant
  (201), the grants that a withdraw ended (200), or why the line names neither (422).

  The Command `move_into_build` (`{"card": ...}`, conductor#325) moves a Card into Build on the Owner's grant. The
  route reads the live grants of the caller's Account that name the Card, and the Authorizer allows the TechLead only
  with one. A refusal (403) names the line that the Owner writes to grant the move. When ObanUniqueJob keeps the
  Command (202), the route spends the grant, and the Reason of the Command names the Owner's line. The fingerprint
  holds the id of the grant, so each grant moves its Card once, and a later grant moves it again. The job carries the id
  too: a move that the Board refuses gives the grant back (conductor#675; `Conductor.Runtime.StateKeeper.Grants`).

  The Command `approve_merge` (`{"card": ...}`, conductor#652) records the Owner's approval of the merge of an
  Irreversible Card on the grant line "merge <repo>#<n>". Its route is the route of `move_into_build`, with its own
  grant and its own line in a refusal. Its job writes the Owner's line on the Card (`Conductor.Commands.ApproveMerge`).

  The Command `set_setting` (conductor#203, conductor#336) saves runtime Settings, such as the Engineer limit
  (guides/architecture/ui-and-operations.md, section 3). It changes no OutsideWorld, so it does not wait in
  ObanUniqueJob: the StateKeeper saves the Settings at once, and each reader reads them at its next pass. It takes two
  forms: `{"settings": {"max_running_cards": 2, ...}}`, and the MCP tool's `{"setting": ..., "value": ...}` with one
  Setting. The Owner may save any Settings. The TechLead may save one Setting only while a live grant of its Account
  names that Setting and that value: the Owner's line "set <setting> to <value>". An Engineer may not. The reply names
  all the Settings after the save (200), and the Owner's line of the grant that the save spent. A refusal (403) of the
  TechLead names the line that the Owner writes to grant the save. A value that a Setting may not take gets one reason
  for each Setting, with nothing saved (422). A refused save or a value out of range spends no grant.
  """

  alias Conductor.Authorizer
  alias Conductor.Inputs.API.Grants
  alias Conductor.Inputs.API.Reply
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @doc """
  The answer of the Command `name`, one of `grant`, `move_into_build`, `approve_merge` and `set_setting`, with `params`
  for `scope`.
  """
  @spec run(Scope.t(), String.t(), map()) :: Reply.answer()
  def run(scope, "grant", %{"line" => line}) when is_binary(line),
    do: granted(scope, Grants.record(scope, line, "terminal"))

  def run(_scope, "grant", _params),
    do: Reply.refusal(422, "the Command grant needs the parameter line, the Owner's words")

  def run(scope, "move_into_build", params), do: card_grant(scope, :move_into_build, params)
  def run(scope, "approve_merge", params), do: card_grant(scope, :approve_merge, params)
  def run(scope, "set_setting", params), do: set_setting(scope, params)

  defp granted(_scope, {:granted, grant}), do: {201, %{granted: grant}}
  defp granted(_scope, {:withdrawn, ended}), do: {200, %{withdrawn: ended}}

  defp granted(scope, {:error, :unauthorized}),
    do: Reply.refusal(403, "the Role #{scope.role} may not grant")

  defp granted(_scope, {:error, reason}), do: Reply.refusal(422, reason)

  # The Owner's line that grants `name` on `card`, which a refusal names.
  defp line_for(:move_into_build, card), do: "move #{card} into Build"
  defp line_for(:approve_merge, card), do: "merge #{card}"

  # A Command that the TechLead sends on the Owner's grant of one Card: `move_into_build` or `approve_merge`.
  defp card_grant(scope, name, %{"card" => card}) when is_binary(card) do
    case keep_card_command(scope, name, card, StateKeeper.now()) do
      :ok ->
        {202, %{kept: name, card: card}}

      {:error, :unauthorized} ->
        Reply.refusal(
          403,
          "the Role #{scope.role} may not #{name} on #{card} with no live grant: " <>
            ~s(the Owner writes "#{line_for(name, card)}" in the TechLead chat to grant it)
        )

      :dropped ->
        Reply.refusal(
          409,
          "a #{name} of #{card} is kept already, so ObanUniqueJob dropped this one"
        )
    end
  end

  defp card_grant(_scope, name, _params),
    do: Reply.refusal(422, "the Command #{name} needs the parameter card, as <repo>#<n>")

  # Asks the Authorizer with the Cards of the caller's live grants of `name`, hands the Command to ObanUniqueJob with
  # the Owner's line for its Reason, and spends the grant of the Card. The grant's id in the fingerprint lets each grant
  # act once. The merge approval also carries the line, which its job writes on the Card.
  defp keep_card_command(scope, name, card, at) do
    live = Enum.filter(Grants.live(scope.account, at), &(&1.rule == "#{name}"))
    grant = Enum.find(live, &(&1.card == card))

    {id, line} = if grant, do: {grant.id, grant.line}, else: {at, nil}
    command = card_command(name, card, "#{card}:#{name}:#{id}", line, grant)

    with :ok <-
           Authorizer.authorize(scope, name, %{card: card, granted: Enum.map(live, & &1.card)}),
         :ok <- EventBus.hand(command, %{role: scope.role, line: line}) do
      spend_card_grant(live, name, grant, at)
    end
  end

  defp card_command(:approve_merge, card, fingerprint, line, _grant),
    do: %{
      command: :approve_merge,
      card: card,
      fingerprint: fingerprint,
      line: line || line_for(:approve_merge, card)
    }

  # The move carries the id of the grant that it spends, so the StateKeeper gives that grant back when the Board refuses
  # the move (conductor#675). The Owner's move spends no grant, and carries none.
  defp card_command(name, card, fingerprint, _line, nil),
    do: %{command: name, card: card, fingerprint: fingerprint}

  defp card_command(name, card, fingerprint, _line, grant),
    do: %{command: name, card: card, fingerprint: fingerprint, grant: grant.id}

  # The Owner acts with no grant, so nothing is spent.
  defp spend_card_grant(_live, _name, nil, _at), do: :ok

  defp spend_card_grant(live, name, grant, at) do
    call = %{card: grant.card, tool: "#{name}", command: "#{name} #{grant.card}"}
    _used = Grants.use(live, name, call, at)
    :ok
  end

  defp set_setting(scope, %{"settings" => %{} = changes}), do: save_settings(scope, changes)

  # The MCP tool's form (conductor#336): one Setting and one value. The tool sends each argument as text.
  defp set_setting(scope, %{"setting" => setting, "value" => value}) when is_binary(setting) do
    case whole(value) do
      {:ok, value} ->
        save_settings(scope, %{setting => value})

      :error ->
        Reply.refusal(
          422,
          "the value of set_setting is a whole number, such as 3, not #{inspect(value)}"
        )
    end
  end

  defp set_setting(_scope, _params),
    do:
      Reply.refusal(
        422,
        "the Command set_setting needs the parameter settings, a map of each Setting's name to its new value, " <>
          "or the parameters setting and value"
      )

  defp whole(value) when is_integer(value), do: {:ok, value}

  defp whole(value) when is_binary(value) do
    case Integer.parse(value) do
      {value, ""} -> {:ok, value}
      _other -> :error
    end
  end

  defp whole(_value), do: :error

  # Asks the Authorizer with the Setting and the value of each live grant of the TechLead, saves `changes`, and spends
  # the grant that names them. A refused save or a save out of range spends nothing.
  defp save_settings(scope, changes) do
    {live, at} = setting_grants(scope)
    granted = Enum.map(live, &{&1.setting, &1.value})

    with :ok <- Authorizer.authorize(scope, :set_setting, %{changes: changes, granted: granted}),
         {:ok, settings} <- StateKeeper.save_settings(changes) do
      {200, saved(settings, spend_setting(live, changes, at))}
    else
      {:error, why} -> setting_refusal(scope, changes, why)
    end
  end

  defp setting_refusal(scope, changes, :unauthorized),
    do: Reply.refusal(403, refused_setting(scope, changes))

  defp setting_refusal(_scope, _changes, {:invalid, reasons}),
    do:
      Reply.refusal(
        422,
        Enum.map_join(reasons, " ", fn {name, reason} -> "#{name}: #{reason}" end)
      )

  defp setting_refusal(_scope, _changes, :save_failed),
    do:
      Reply.refusal(
        503,
        "the StateKeeper could not save the Settings; nothing changed, try again"
      )

  # Only the TechLead saves with a grant; the Owner needs none, and an Engineer may not save. So only the TechLead's
  # save reads the time, which a call before the first Clock Fact does not have.
  defp setting_grants(%Scope{role: :tech_lead} = scope) do
    at = StateKeeper.now()
    {Enum.filter(Grants.live(scope.account, at), &(&1.rule == "set_setting")), at}
  end

  defp setting_grants(_scope), do: {[], nil}

  defp spend_setting(live, changes, at) do
    case Enum.find(live, &(Map.to_list(changes) == [{&1.setting, &1.value}])) do
      nil ->
        nil

      grant ->
        call = %{
          card: nil,
          tool: "set_setting",
          command: "set_setting #{grant.setting} #{grant.value}"
        }

        _used = Grants.use([grant], :set_setting, call, at)
        grant.line
    end
  end

  defp saved(settings, nil), do: %{saved: settings}
  defp saved(settings, line), do: %{saved: settings, spent: line}

  defp refused_setting(%Scope{role: :tech_lead}, changes) when map_size(changes) == 1 do
    [{setting, value}] = Map.to_list(changes)

    "the Role tech_lead may not set_setting #{setting} to #{inspect(value)} with no live grant that names that " <>
      ~s(value: the Owner writes "set #{setting} to #{inspect(value)}" in the TechLead chat to grant it)
  end

  defp refused_setting(%Scope{role: :tech_lead}, _changes),
    do:
      "the Role tech_lead may not set_setting more than one Setting in one call: each grant of the Owner names one " <>
        "Setting and one value"

  defp refused_setting(scope, _changes),
    do:
      "the Role #{scope.role} may not set_setting; only the Owner saves Settings, and the TechLead saves one with " <>
        "the Owner's grant"
end
