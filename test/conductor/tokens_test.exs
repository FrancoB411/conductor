defmodule Conductor.TokensTest do
  @moduledoc "Conductor signs the Engineer token and the TechLead token, each with its own salt (lib/conductor/tokens.ex)."

  use ExUnit.Case, async: true

  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens

  test "an Engineer token proves its Card, and a TechLead token proves the TechLead" do
    assert Tokens.verify(TokenFiles.engineer("conductor#97")) ==
             {:ok, {:engineer, "conductor#97"}}

    assert Tokens.verify(Tokens.tech_lead()) == {:ok, {:tech_lead, "dendral-tech-lead"}}
  end

  test "the start of Conductor wrote a TechLead token that only Conductor's Linux user reads" do
    file = Path.join(Application.fetch_env!(:conductor, Tokens)[:folder], "tech-lead")
    assert Tokens.verify(File.read!(file)) == {:ok, {:tech_lead, "dendral-tech-lead"}}
    assert File.stat!(file).mode |> Bitwise.band(0o777) == 0o600
    assert File.stat!(Path.dirname(file)).mode |> Bitwise.band(0o777) == 0o700
  end

  test "a token that no key of Conductor signed is invalid" do
    for token <- ["", "SFMyNTY.forged.token", TokenFiles.engineer("conductor#97") <> "x"] do
      assert Tokens.verify(token) == {:error, :invalid}
    end
  end

  test "a token signed with the committed secret_key_base is invalid: only the secret in memory signs" do
    committed = Application.fetch_env!(:conductor, ConductorWeb.Endpoint)[:secret_key_base]

    for salt <- ["conductor engineer token", "conductor tech lead token"] do
      assert Tokens.verify(Phoenix.Token.sign(committed, salt, "conductor#97")) ==
               {:error, :invalid}
    end
  end

  test "a token of the same secret with another salt is invalid" do
    assert Tokens.verify(Phoenix.Token.sign(secret(), "user socket", "conductor#97")) ==
             {:error, :invalid}
  end

  test "no token ends on a clock: a token signed long ago still proves its Card" do
    old = Phoenix.Token.sign(secret(), "conductor engineer token", "conductor#1", signed_at: 0)
    assert Tokens.verify(old) == {:ok, {:engineer, "conductor#1"}}
  end

  # The secret that the application made at its start, in memory only.
  defp secret, do: :persistent_term.get(Tokens)
end
