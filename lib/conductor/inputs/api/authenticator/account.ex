defmodule Conductor.Inputs.API.Authenticator.Account do
  @moduledoc """
  The rules by which the Authenticator maps a Linux user and a token to a Scope
  (docs/decisions/0029-api-and-authenticator.md). Both proofs must agree:

  - The Owner's Linux user is the Owner. He needs no token.
  - The Linux user that runs Conductor needs a token: the TechLead token, or the Engineer token of one Card.
  - A Card's Linux user (`card-<repo>-<n>`) needs the Engineer token of that same Card. Each Engineer runs as its
    Card's Linux user (conductor#107), so the kernel names its Card, and a token of another Card fails.
  - Any other Linux user has no Account.

  An Engineer token holds only while its Card is in Build or Review, as the StateKeeper's `Column` Fact says. So a token
  ends with its Card, never on a clock (the harness's tokens held 30 days after their Engineer stopped).
  """

  # shortcut: [sc-f1c0041b] the Linux user of Conductor may still send an Engineer token, for each Engineer that a copy
  # of Conductor before conductor#107 started as that user; the upgrade path is that user sends only the TechLead
  # token, once no such Engineer runs, conductor#273

  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope
  alias Conductor.Tokens

  @live ["Build", "Review"]

  @doc """
  The Scope of Linux user `user` with `token` (nil for none), or why there is none. `names` holds the Owner's Linux
  user (`:owner`) and the Linux user that runs Conductor (`:conductor`).
  """
  @spec scope(String.t(), String.t() | nil, keyword()) :: {:ok, Scope.t()} | {:error, String.t()}
  def scope(user, token, names) do
    cond do
      user == names[:owner] -> {:ok, Scope.for_account(user, :owner)}
      user == names[:conductor] -> by_token(token, nil)
      card = card_of_user(user) -> by_token(token, {user, card})
      true -> {:error, "the Linux user #{user} has no Account of Conductor"}
    end
  end

  defp by_token(nil, _user),
    do:
      {:error, "no token: send the TechLead or Engineer token as `Authorization: Bearer <token>`"}

  defp by_token(token, user) do
    case Tokens.verify(token) do
      {:ok, {:tech_lead, account}} -> tech_lead(account, user)
      {:ok, {:engineer, card}} -> engineer(card, user)
      {:error, :invalid} -> {:error, "the token is invalid: no key of Conductor signed it"}
    end
  end

  defp tech_lead(account, nil), do: {:ok, Scope.for_account(account, :tech_lead)}

  defp tech_lead(_account, {name, card}),
    do:
      {:error, "a TechLead token, but the Linux user #{name} needs the Engineer token of #{card}"}

  defp engineer(card, nil), do: live(card)
  defp engineer(card, {_name, card}), do: live(card)

  defp engineer(card, {name, _card}),
    do: {:error, "the token names #{card}, but the Linux user #{name} is of another Card"}

  # An Engineer token holds while its Card is in Build or Review.
  defp live(card) do
    case StateKeeper.column(card) do
      column when column in @live ->
        {:ok, Scope.for_engineer(card)}

      column ->
        {:error, "the Engineer token of #{card} ended: the Card is in #{column || "no column"}"}
    end
  end

  # The Card of a Linux user `card-<repo>-<n>`, as `<repo>#<n>`; nil for any other user.
  defp card_of_user(user) do
    case Regex.run(~r/\Acard-(.+)-(\d+)\z/, user) do
      [_user, repo, number] -> "#{repo}##{number}"
      nil -> nil
    end
  end
end
