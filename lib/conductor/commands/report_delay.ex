defmodule Conductor.Commands.ReportDelay do
  @moduledoc """
  Alerts the Owner of a Delay (conductor#83, conductor#207): it sends the Owner one message through the Activepieces
  Adapter, an email, so the Owner learns of the Delay without the Board. The Progress page (conductor#182) shows the
  Delay on the Owner's to-do list until the Stop ends, so Conductor writes no label and no comment on the Card.

  The Delay is the key of the message. The CommandPicker picks the Command once for each Delay, with the fingerprint
  `<card>:delay:<stop id>`, and ObanUniqueJob keeps that job in SQLite with no end, so the Command picked again for
  the same Delay, also after a restart, is dropped. Oban runs again only a job that failed, so a sent message is never
  sent again. A flow that does not answer fails the run, and Oban tries it again; the Progress page shows the Delay in
  the meantime. With no webhook in the config, it logs one warning and sends nothing.

  It also alerts the Owner of a capacity signal that passed its budget (conductor#669). `card` is then the name of the
  signal, such as `server swap`, and the fingerprint is `<signal>:over:<time of the crossing>`.

  It asks the Authorizer first; only the system Scope and the Owner may report a Delay.
  """

  use Conductor.Command, name: :report_delay, params: [card: "card", text: "text"]

  require Logger

  alias Conductor.Adapters.Activepieces
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Sends the Owner one message with the text `text` of the Delay of `card`, when `scope` may report a Delay."
  @spec run(Scope.t(), %{card: String.t(), text: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, text: text}) do
    with :ok <- Authorizer.authorize(scope, :report_delay, card), do: notify(card, text)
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

  # The text without its HTML markers, which an email shows as text, under the name of the Card.
  defp message(card, text) do
    words = text |> String.replace(~r/<!--.*?-->/s, "") |> String.trim()
    %{subject: "Conductor: #{about(card)}", text: "#{card}\n\n#{words}"}
  end

  # Only the name of a Card holds `#`: any other key is a capacity signal.
  defp about(card),
    do:
      if(String.contains?(card, "#"),
        do: "a Delay on #{card}",
        else: "#{card} is past its budget"
      )
end
