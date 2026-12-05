defmodule Conductor.Commands.ReportDelay do
  @moduledoc """
  Alerts the Owner of a Delay (conductor#83, conductor#207): it adds the `Delay` label to the Card, writes one comment
  with the Cause of the Stop and its start, and last sends the Owner one message through the Activepieces Adapter. A
  filter on the `Delay` label of the Board is the Owner's to-do list, and the message is an email, so the Owner learns
  of the Delay without the Board. ShowState removes the label when the Stop ends.

  The Delay is the key of the message. The CommandPicker picks the Command once for each Delay, with the fingerprint
  `<card>:delay:<stop id>`, and ObanUniqueJob keeps that job in SQLite with no end, so the Command picked again for
  the same Delay, also after a restart, is dropped. The message is the last act of the job: a job that fails before it
  sends nothing, and Oban runs again only a job that failed, so a sent message is never sent again. A run again adds
  the label with no change, and writes no second comment. A flow that does not answer fails the run,
  and Oban tries it again; the label and the comment show the Delay in the meantime. With no webhook in the config,
  it logs one warning and writes the label and the comment, as before conductor#207.

  It asks the Authorizer first; only the system Scope and the Owner may report a Delay.
  """

  # shortcut: [sc-e64da578] the Delay label and a comment alert the Owner; the upgrade path is conductor#182

  use Conductor.Command, name: :report_delay, params: [card: "card", text: "text"]

  require Logger

  alias Conductor.Adapters.Activepieces
  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc """
  Adds the `Delay` label to `card`, writes the comment `text` when the Card holds no such comment yet, and sends the
  Owner one message, when `scope` may report a Delay.
  """
  @spec run(Scope.t(), %{card: String.t(), text: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, text: text}) do
    with :ok <- Authorizer.authorize(scope, :report_delay, card),
         :ok <- GitHost.add_label(card, "Delay"),
         :ok <- comment(card, text) do
      notify(card, text)
    end
  end

  # A run again finds the comment of the run before, and writes no second one.
  defp comment(card, text) do
    with {:ok, comments} <- GitHost.comments(card) do
      if Enum.any?(comments, &(String.trim(&1) == String.trim(text))),
        do: :ok,
        else: GitHost.add_comment(card, text)
    end
  end

  defp notify(card, text) do
    case Activepieces.notify(message(card, text)) do
      {:error, :no_url} ->
        Logger.warning(
          "Conductor sent no message for the Delay of #{card}: ACTIVEPIECES_ALERT_URL is not set"
        )

        :ok

      result ->
        result
    end
  end

  # The comment without its HTML markers, which an email shows as text, under the name of the Card.
  defp message(card, text) do
    words = text |> String.replace(~r/<!--.*?-->/s, "") |> String.trim()
    %{subject: "Conductor: a Delay on #{card}", text: "#{card}\n\n#{words}"}
  end
end
