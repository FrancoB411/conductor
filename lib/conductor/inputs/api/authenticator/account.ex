defmodule Conductor.Inputs.API.Authenticator.Account do
  @moduledoc """
  The rules by which the Authenticator maps a Linux user and a token to a Scope
  (docs/decisions/0029-api-and-authenticator.md). Both proofs must agree:

  - The Owner's Linux user is the Owner. He needs no token.
  - The Linux user that runs Conductor needs the TechLead token. No Engineer runs as that user (conductor#273), so an
    Engineer token from it fails.
  - A Card's Linux user (`card-<repo>-<n>`) needs the Engineer token of that same Card. Each Engineer runs as its
    Card's Linux user (conductor#107), so the kernel names its Card, and a token of another Card fails.
  - Any other Linux user has no Account.

  An Engineer token holds only while its Card is in Build or Review, as the StateKeeper's `Column` Fact says. So a token
  ends with its Card, never on a clock (the harness's tokens held 30 days after their Engineer stopped). While no
  `Column` Fact of the Card came since the start of Conductor, its column is unknown (conductor#649): the answer is
  "retry", never "ended", so a Deploy locks no Engineer out of its tools.
  """

  alias Conductor.Core.CommandPicker
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope
  alias Conductor.Tokens

  # The columns where an Engineer works, from the one column list of the CommandPicker (conductor#587).
  @live CommandPicker.columns(:build, :review)

  @doc """
  The Scope of Linux user `user` with `token` (nil for none), or why there is none. `names` holds the Owner's Linux
  user (`:owner`) and the Linux user that runs Conductor (`:conductor`).
  """
  @spec scope(String.t(), String.t() | nil, keyword()) ::
          {:ok, Scope.t()} | {:error, String.t()} | {:retry, String.t()}
  def scope(user, token, names) do
    cond do
      user == names[:owner] -> {:ok, Scope.for_account(user, :owner)}
      user == names[:conductor] -> by_token(token, {:conductor, user})
      card = Scope.card_of(user, StateKeeper.cards()) -> by_token(token, {user, card})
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

  defp tech_lead(account, {:conductor, _name}), do: {:ok, Scope.for_account(account, :tech_lead)}

  defp tech_lead(_account, {name, card}),
    do:
      {:error, "a TechLead token, but the Linux user #{name} needs the Engineer token of #{card}"}

  defp engineer(_card, {:conductor, name}),
    do:
      {:error,
       "an Engineer token, but the Linux user #{name} runs Conductor and needs the TechLead token"}

  # The Linux user is the Engineer of the token's Card when its name is the Card's (`Scope.engineer_name/1`), the
  # capitals of the repo aside.
  defp engineer(card, {name, _card}) do
    if Scope.engineer_name(card) == name, do: live(card), else: other_card(card, name)
  end

  defp other_card(card, name),
    do: {:error, "the token names #{card}, but the Linux user #{name} is of another Card"}

  # An Engineer token holds while its Card is in Build or Review. An unknown column asks the caller to retry.
  defp live(card) do
    case StateKeeper.column(card) do
      column when column in @live ->
        {:ok, Scope.for_engineer(card)}

      :unknown ->
        {:retry,
         "retry: Conductor has not read the Board column of #{card} since its start; call again in a minute"}

      column ->
        {:error, "the Engineer token of #{card} ended: the Card is in #{column || "no column"}"}
    end
  end
end
