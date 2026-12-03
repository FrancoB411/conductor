defmodule Conductor.TokensTest do
  @moduledoc "Conductor signs the Engineer token and the TechLead token, each with its own salt (lib/conductor/tokens.ex)."

  use ExUnit.Case, async: true

  alias Conductor.Tokens

  test "an Engineer token proves its Card, and a TechLead token proves the TechLead" do
    assert Tokens.verify(Tokens.engineer("conductor#97")) == {:ok, {:engineer, "conductor#97"}}
    assert Tokens.verify(Tokens.tech_lead()) == {:ok, {:tech_lead, "dendral-tech-lead"}}
  end

  test "a token that no key of Conductor signed is invalid" do
    for token <- ["", "SFMyNTY.forged.token", Tokens.engineer("conductor#97") <> "x"] do
      assert Tokens.verify(token) == {:error, :invalid}
    end
  end

  test "a token of the same secret with another salt is invalid" do
    secret = Application.fetch_env!(:conductor, ConductorWeb.Endpoint)[:secret_key_base]

    assert Tokens.verify(Phoenix.Token.sign(secret, "user socket", "conductor#97")) ==
             {:error, :invalid}
  end

  test "no token ends on a clock: a token signed long ago still proves its Card" do
    secret = Application.fetch_env!(:conductor, ConductorWeb.Endpoint)[:secret_key_base]
    old = Phoenix.Token.sign(secret, "conductor engineer token", "conductor#1", signed_at: 0)
    assert Tokens.verify(old) == {:ok, {:engineer, "conductor#1"}}
  end
end
