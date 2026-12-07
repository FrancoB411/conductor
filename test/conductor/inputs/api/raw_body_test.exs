defmodule Conductor.Inputs.API.RawBodyTest do
  @moduledoc """
  The Endpoint's body reader keeps the raw body of a webhook only (lib/conductor/inputs/api/raw_body.ex).
  """

  use ExUnit.Case, async: true

  alias Conductor.Inputs.API.RawBody
  alias Plug.Test

  test "it keeps the raw body of a webhook" do
    conn = Test.conn(:post, "/api/webhooks/gitea", ~s({"a":1}))
    assert {:ok, ~s({"a":1}), conn} = RawBody.read_body(conn, [])
    assert RawBody.of(conn) == ~s({"a":1})
  end

  test "it reads the body of any other route and keeps none of it" do
    conn = Test.conn(:post, "/api/commands/start_engineer", ~s({"card":"conductor#1"}))
    assert {:ok, ~s({"card":"conductor#1"}), conn} = RawBody.read_body(conn, [])
    assert RawBody.of(conn) == ""
  end
end
