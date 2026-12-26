defmodule Conductor.Commands.ReportDelay do
  @moduledoc """
  Asks the Owner for one act by email (conductor#83, conductor#207, conductor#782): it sends one message through the
  Activepieces Adapter, so the Owner learns of it without the Board. The Progress page (conductor#182) shows the Delay on
  the Owner's to-do list until the Stop ends, so Conductor writes no label and no comment on the Card.

  The subject is "Conductor needs you: <title of the Card>", or the Card when no Fact names its title. The first line is
  the one act of the Owner. The link of the Card and the text of the Delay follow.

  The CommandPicker picks the Command only for what the Owner ends (`CommandPicker.show/1`): a Delay of a Stop that the
  Owner ends, and a to-do list that the TechLead does not read in time. The key of a Delay is its act, and ObanUniqueJob
  drops a repeat for 24 hours, also after a restart. So a Card that changes and still waits on the same act sends no
  second email. Oban runs again only a job that failed, so a sent message is never sent again. A flow that does not answer
  fails the run, and Oban tries it again; the Progress page shows the Delay in the meantime. With no webhook in the
  config, it logs one warning and sends nothing.

  It asks the Authorizer first; only the system Scope and the Owner may report a Delay.
  """

  use Conductor.Command,
    name: :report_delay,
    params: [card: "card", text: "text"],
    optional: [act: "act", title: "title"]

  require Logger

  alias Conductor.Adapters.Activepieces
  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Core.ToDo
  alias Conductor.Scope

  # The act of a job of the form before conductor#782, which names none. Oban ends such a job at most 30 minutes after
  # its first try, so this use ends soon after the deploy of conductor#782.
  @no_act "Read the last comment of the Card."

  @doc """
  Sends the Owner one message that asks for `act` on `card`, with the text `text`, when `scope` may report a Delay.
  """
  @spec run(Scope.t(), %{
          required(:card) => String.t(),
          required(:text) => String.t(),
          optional(:act) => String.t(),
          optional(:title) => String.t() | nil
        }) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, text: _text} = params) do
    with :ok <- Authorizer.authorize(scope, :report_delay, card), do: notify(card, params)
  end

  defp notify(card, params) do
    case Activepieces.notify(message(card, params)) do
      {:error, :no_url} ->
        Logger.warning(
          "Conductor sent no message for the Delay of #{card}: ACTIVEPIECES_ALERT_URL is not set"
        )

        :ok

      result ->
        result
    end
  end

  # The act on the first line, then the Card with its link, then the text without its HTML markers, which an email shows
  # as text.
  defp message(card, %{text: text} = params) do
    words = text |> String.replace(~r/<!--.*?-->/s, "") |> String.trim()

    parts =
      [params[:act] || @no_act] ++ link(card) ++ [ToDo.with_links(words, &GitHost.card_link/1)]

    %{subject: "Conductor needs you: #{params[:title] || card}", text: Enum.join(parts, "\n\n")}
  end

  # Only the name of a Card holds `#`: the key `tech-lead` has no page.
  defp link(card),
    do: if(String.contains?(card, "#"), do: ["#{card}: #{GitHost.card_link(card)}"], else: [])
end
