defmodule Conductor.Commands.ReportDelay do
  @moduledoc """
  Alerts the Owner of a Delay (conductor#83, conductor#207): it adds the `Delay` label to the Card, sends the Owner one
  message through the Activepieces Adapter, and writes one comment with the Cause of the Stop and its start. A filter
  on the `Delay` label of the Board is the Owner's to-do list, and the message is an email, so the Owner learns of the
  Delay without the Board. The CommandPicker picks it once for each Stop that passes its time budget, and
  ObanUniqueJob drops a repeat; ShowState removes the label when the Stop ends.

  The comment comes last, as the receipt of the alert: a run that finds the same comment on the Card ends and sends
  nothing, so a retry of the job or a run by hand sends no second message, also after a restart. A flow that does not
  answer fails the run, and Oban tries it again; the label shows the Delay in the meantime. With no webhook in the
  config, it logs one warning and writes the label and the comment, as before conductor#207.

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
  Adds the `Delay` label to `card`, sends the Owner one message and writes the comment `text`, when `scope` may report
  a Delay and the Card holds no such comment yet.
  """
  @spec run(Scope.t(), %{card: String.t(), text: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, text: text}) do
    with :ok <- Authorizer.authorize(scope, :report_delay, card),
         {:ok, comments} <- GitHost.comments(card) do
      if Enum.any?(comments, &(String.trim(&1) == String.trim(text))),
        do: :ok,
        else: alert(card, text)
    end
  end

  defp alert(card, text) do
    with :ok <- GitHost.add_label(card, "Delay"),
         :ok <- notify(card, text),
         do: GitHost.add_comment(card, text)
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
