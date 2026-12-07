defmodule Conductor.Inputs.API.Authenticator.SignatureTest do
  @moduledoc """
  The Authenticator checks the signature of a webhook of Gitea (lib/conductor/inputs/api/authenticator/signature.ex).
  The scenarios of conductor#97 send a signed and a wrongly signed webhook; these tests give the two other refusals.
  """

  use ExUnit.Case, async: true

  alias Conductor.Inputs.API.Authenticator.Signature
  alias Plug.Test

  test "with no webhook secret, Conductor takes no webhook" do
    conn = Test.conn(:post, "/api/webhooks/gitea", "{}")

    for secret <- [nil, ""] do
      assert {:error, reason} = Signature.check(conn, secret)
      assert reason =~ "GITEA_WEBHOOK_SECRET"
    end
  end

  test "a webhook with no signature header is refused" do
    conn = Test.conn(:post, "/api/webhooks/gitea", "{}")
    assert {:error, reason} = Signature.check(conn, "a secret")
    assert reason =~ "X-Gitea-Signature"
  end
end
