defmodule Conductor.Commands.TellTechLead do
  @moduledoc """
  Types the TechLead's whole to-do list into the TechLead's session, as Conductor tells an Engineer (conductor#275).
  The CommandPicker picks it once for each list, by the list's fingerprint, when the list got a new item that needs the
  TechLead to act while the TechLead's session was between turns (`Conductor.Core.ToDoReads`). A quiet item, such as
  `ci-running` within "No CI started after", types nothing (`Conductor.Core.Stops.needs_action?/1`, conductor#446,
  conductor#516). The AI Session Adapter fills the prompt
  `priv/prompts/tech_lead/to_do.md` with the fingerprint, the time, the count and the items, and types it. Each item
  of a Card names the link of the Card's page that the Git host gives, the form that the Owner opens from any device
  (`Conductor.Core.ToDo.with_links/2`, conductor#505).

  It never types during a turn: while the TechLead works on a turn, the Command waits 30 seconds and asks again (Oban's
  snooze). With no TechLead session, the typing fails, and Oban tries it again: the items wait for a read, so the
  Owner hears of each one that nobody reads in time.

  It asks the Authorizer first; only the system Scope and the Owner may tell the TechLead.

  **Bound:** one job for each list. ObanUniqueJob keeps it, and Oban's Pruner deletes it 30 days after it ran.
  """

  use Conductor.Command,
    name: :tell_tech_lead,
    params: [card: "card", fingerprint: "fingerprint", count: "count", text: "text", at: "at"]

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Core.ToDo
  alias Conductor.Scope
  alias Conductor.Turns

  # The seconds between two asks while the TechLead works on a turn.
  @wait 30

  @doc """
  Types the list `fingerprint` of `count` items, `text`, as it was at `at`, into the TechLead's session, when `scope` may do it: at once
  when the TechLead is between turns, `{:snooze, seconds}` while it works on a turn, and an error when no session runs.
  """
  @spec run(Scope.t(), %{
          card: String.t(),
          fingerprint: String.t(),
          count: pos_integer(),
          text: String.t(),
          at: String.t()
        }) :: :ok | {:snooze, pos_integer()} | {:error, term()}
  def run(%Scope{} = scope, %{fingerprint: fingerprint, count: count, text: text, at: at}) do
    with :ok <- Authorizer.authorize(scope, :tell_tech_lead) do
      cond do
        not AISession.tech_lead_running?() ->
          {:error, :no_tech_lead_session}

        Turns.between?(:tech_lead) ->
          AISession.tell_to_do(%{
            fingerprint: fingerprint,
            count: count,
            text: ToDo.with_links(text, &GitHost.card_link/1),
            at: at
          })

        true ->
          {:snooze, @wait}
      end
    end
  end
end
