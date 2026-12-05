defmodule Conductor.Commands.ShowState do
  @moduledoc """
  Shows what a Card is doing now on the Board: one `Now: <state>` label, such as `Now: waiting on CI` (conductor#83).
  The CommandPicker picks it when a Stop of the Card has lasted 2 minutes, and when such a Stop or a Delay ends, with
  `Now: working`. It removes each other `Now:` label of the Card, so the Card holds one, and Gitea's timeline of the
  Card shows when the label came, so the Owner sees for how long. At the end of a Stop it also removes the `Delay`
  label.

  It asks the Authorizer first; only the system Scope and the Owner may show the state of a Card.
  """

  # shortcut: [sc-2e774f7f] Board labels show the state of each Card; the upgrade path is conductor#182

  use Conductor.Command, name: :show_state, params: [card: "card", label: "text", ended: "ended"]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Puts `label` on `card` in place of its other `Now:` labels, and removes `Delay` when the Stop `ended`."
  @spec run(Scope.t(), %{card: String.t(), label: String.t(), ended: boolean()}) ::
          :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, label: label, ended: ended}) do
    with :ok <- Authorizer.authorize(scope, :show_state, card),
         {:ok, %{labels: labels}} <- GitHost.card(card),
         :ok <- remove(card, for(old <- labels, old != label, gone?(old, ended), do: old)),
         do: GitHost.add_label(card, label)
  end

  defp gone?("Now: " <> _state, _ended), do: true
  defp gone?("Delay", ended), do: ended
  defp gone?(_label, _ended), do: false

  defp remove(_card, []), do: :ok

  defp remove(card, [label | rest]) do
    with :ok <- GitHost.remove_label(card, label), do: remove(card, rest)
  end
end
