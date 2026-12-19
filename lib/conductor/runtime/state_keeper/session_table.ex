defmodule Conductor.Runtime.StateKeeper.SessionTable do
  @moduledoc """
  The helper of the StateKeeper that reads and writes the `session_states` table, for `StateKeeper.SessionStates`
  (conductor#121). Only that helper calls it, so the StateKeeper stays the one owner of the table
  (guides/architecture/boundary.md, rule 11).

  No function raises. A failed read or write (a busy SQLite, for one) gives `:error` and one error line in the log, so
  the StateKeeper goes on. The state in memory stays right, and the next hook that changes the state writes it again.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.Refusal
  alias Conductor.Runtime.StateKeeper.Safely
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.SessionState

  # The longest text that a row keeps, as a Stop keeps (`Conductor.Core.Stops`).
  @text_length 4000

  @doc "The state of each session that the table holds, by session: `:tech_lead` for the row `tech-lead`."
  @spec all() :: {:ok, %{(String.t() | :tech_lead) => Engineer.t()}} | :error
  def all do
    Safely.run("read the states of the AI sessions", fn ->
      Map.new(Repo.all(SessionState), &{session(&1.session), engineer(&1)})
    end)
  end

  @doc "Writes `engineer`, the state of `session`, over its row."
  @spec put(String.t() | :tech_lead, Engineer.t()) :: {:ok, term()} | :error
  def put(session, %Engineer{} = engineer) do
    Safely.run("write the state of the AI session #{key(session)}", fn ->
      Repo.insert!(
        %SessionState{
          session: key(session),
          hook: engineer.hook,
          at: engineer.at && DateTime.to_unix(engineer.at),
          text: engineer.text && String.slice(engineer.text, 0, @text_length),
          from: engineer.from,
          list: engineer.list,
          seq: engineer.seq,
          jobs: engineer.jobs,
          refused: refused_row(engineer)
        },
        on_conflict: :replace_all,
        conflict_target: :session
      )
    end)
  end

  @doc "Deletes the row of `session`."
  @spec delete(String.t() | :tech_lead) :: {:ok, term()} | :error
  def delete(session) do
    Safely.run("delete the state of the AI session #{key(session)}", fn ->
      key = key(session)
      Repo.delete_all(from(row in SessionState, where: row.session == ^key))
    end)
  end

  defp key(:tech_lead), do: "tech-lead"
  defp key(card), do: card

  defp session("tech-lead"), do: :tech_lead
  defp session(card), do: card

  defp engineer(row),
    do: %Engineer{
      card: row.session,
      session: nil,
      hook: row.hook,
      at: row.at && DateTime.from_unix!(row.at),
      text: row.text,
      from: row.from,
      list: row.list,
      seq: row.seq,
      jobs: row.jobs,
      refused: refusal(row.session, row.refused),
      stuck: stuck(row.refused),
      # Only a StopFailure of a lost login sets the hook `StopFailure`, and only a turn moves the hook on from it, which
      # starts with the prompt that clears it (conductor#564).
      logged_out: row.hook == "StopFailure"
    }

  # The refusal that the session is stuck on, and how, as the JSON of the column `refused` (conductor#512); nil for
  # none.
  defp refused_row(%Engineer{refused: %Refusal{} = refusal, stuck: stuck}) when stuck != nil,
    do: %{
      "tool" => refusal.tool,
      "command" => refusal.command,
      "description" => refusal.description,
      "reason" => refusal.reason,
      "at" => refusal.at,
      "stuck" => Atom.to_string(stuck)
    }

  defp refused_row(_engineer), do: nil

  defp refusal(session, %{"tool" => tool, "command" => command, "reason" => reason} = row),
    do: %Refusal{
      card: session,
      tool: tool,
      command: command,
      description: row["description"],
      reason: reason,
      at: row["at"]
    }

  defp refusal(_session, _row), do: nil

  defp stuck(%{"stuck" => "newest"}), do: :newest
  defp stuck(%{"stuck" => "turn_ended"}), do: :turn_ended
  defp stuck(_row), do: nil
end
