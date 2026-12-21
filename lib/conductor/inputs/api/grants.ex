defmodule Conductor.Inputs.API.Grants do
  @moduledoc """
  Records the Owner's grant line (guides/architecture/tool-policy.md, section 4; conductor#72). The line comes on one
  of three paths, and `via` names it:

  - `terminal`: the Owner sends it with the Command `grant` (`POST /api/commands/grant`, `{"line": ...}`).
  - `tech lead chat`: the Owner types it in the TechLead's chat, and the TechLead's UserPromptSubmit hook sends it
    (`Conductor.Inputs.API.HookRoute`). The grant is the Owner's: the line acts with the Owner's Scope.
  - `tech lead click`: the Owner clicks an option of the TechLead's question, such as "start conductor#506", and the
    TechLead's PostToolUse hook sends the option's label (`Conductor.Inputs.API.OwnerLine`, conductor#507). The same
    reader reads the label as a typed line.

  The Authorizer refuses the Command `grant` for every Role but the Owner, and reads the line into its fields. The
  StateKeeper records the grant with the Owner's line as written. It lasts `write_grant_max_min` minutes at most
  (`config :conductor, Conductor.Inputs.API`).

  The line "set <setting> to <value>" (conductor#336) records one grant of the TechLead that names that Setting and that
  value, which the Command `set_setting` spends.

  A line that names several Cards, such as "move <repo>#<n> and <repo>#<n> into Build" (conductor#325), records one
  grant for each Card, and the reply names the list.

  "yes", "go" or "do it" grants the move of the one Card that the last line of the TechLead's last reply offers, as
  "Start card <repo>#<n>: <title>?" (conductor#461). The StateKeeper gives that reply while the TechLead is between
  turns (`Conductor.Runtime.StateKeeper.last_reply/0`): the reply that the Owner saw. Each line typed into the chat
  starts a turn, so it ends the offer, and a second "yes" grants nothing. A bare number, as in "build 446", names the
  one Card that the StateKeeper holds with that number.

  A Card has one live grant of a move into Build at most: a line that grants the move of a Card that has one records
  no second grant, and the reply names the live one. So each grant moves its Card once, and two lines never move it
  twice. The line "merge <repo>#<n>" (conductor#652) records one grant of the TechLead that names that Card, which the
  Command `approve_merge` spends, and a Card has one live grant of its merge at most too.

  Each start or end of a grant changes the deny rules that the settings of the Account's session hold, so it hands the
  Command `write_settings` (`Conductor.Inputs.API.SettingsJob`).
  """

  alias Conductor.Authorizer
  alias Conductor.Inputs.API.SettingsJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  # The grants that a Card has one live grant of at most: the move into Build, and the merge (conductor#652).
  @one_per_card ["move_into_build", "approve_merge"]

  @typedoc "What a grant line did."
  @type result ::
          {:granted, map() | [map()]}
          | {:withdrawn, [map()]}
          | {:error, :unauthorized}
          | {:error, String.t()}

  @doc "Records the grant or the withdraw of `line` for the Owner's `scope`, sent by `via`; or why not."
  @spec record(Scope.t(), String.t(), String.t()) :: result()
  def record(%Scope{} = scope, line, via) do
    with :ok <- Authorizer.authorize(scope, :grant) do
      case Authorizer.read_grant(line, context()) do
        {:grant, fields} ->
          grant(scope, fields, line, via)

        {:grants, many} ->
          {:granted, for(fields <- many, do: elem(grant(scope, fields, line, via), 1))}

        {:withdraw, account} ->
          withdraw(account)

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  # The TechLead's last reply, from which "yes" reads the offer, and the Cards by which a bare number names one Card.
  defp context, do: %{reply: StateKeeper.last_reply(), cards: StateKeeper.cards()}

  @doc "The Owner's Scope, for a line of the Owner that the TechLead's chat relays."
  @spec owner() :: Scope.t()
  def owner do
    owner = Application.fetch_env!(:conductor, Conductor.Inputs.API.Authenticator)[:owner]
    Scope.for_account(owner, :owner)
  end

  defp grant(scope, %{rule: rule} = fields, line, via) when rule in @one_per_card do
    at = StateKeeper.now()

    case Enum.find(live(fields.account, at), &(&1.rule == rule and &1.card == fields.card)) do
      nil -> record_grant(scope, fields, line, via, at)
      grant -> {:granted, grant}
    end
  end

  defp grant(scope, fields, line, via),
    do: record_grant(scope, fields, line, via, StateKeeper.now())

  defp record_grant(scope, fields, line, via, at) do
    {:ok, grant} =
      StateKeeper.grant(
        %{
          account: fields.account,
          rule: fields.rule,
          card: fields.card,
          setting: Map.get(fields, :setting),
          value: Map.get(fields, :value),
          count: fields.count,
          line: line,
          granted_by: scope.account,
          via: via,
          expires_at: at + max_minutes() * 60
        },
        at
      )

    SettingsJob.hand(grant.account, "grant-#{grant.id}-start")
    {:granted, grant}
  end

  @doc """
  The live grants of `account` at `at`. A grant whose time ran out ends at this read, and the settings take its rule
  back.
  """
  @spec live(String.t(), integer()) :: [map()]
  def live(account, at) do
    {live, late} = StateKeeper.live_grants(account, at)
    Enum.each(late, &SettingsJob.hand(account, "grant-#{&1.id}-end"))
    live
  end

  @doc """
  Counts one use, at `at`, of the grant of `live` that lifts `rule` for the tool call `call` (its Card, tool and
  command), and gives the grant. The settings take the rule back when the grant ends.
  """
  @spec use(
          [map()],
          atom(),
          %{card: String.t() | nil, tool: String.t(), command: String.t()},
          integer()
        ) :: map()
  def use(live, rule, call, at) do
    grant = Enum.find(live, &(&1.rule == to_string(rule) and &1.card in [nil, call.card]))
    used = StateKeeper.use_grant(grant.id, %{tool: call.tool, command: call.command}, at)
    if used.ended_why, do: SettingsJob.hand(grant.account, "grant-#{used.id}-end")
    used
  end

  defp withdraw(account) do
    ended = StateKeeper.withdraw(account, StateKeeper.now())
    Enum.each(ended, &SettingsJob.hand(account, "grant-#{&1.id}-end"))
    {:withdrawn, ended}
  end

  defp max_minutes,
    do: Application.fetch_env!(:conductor, Conductor.Inputs.API)[:write_grant_max_min]
end
