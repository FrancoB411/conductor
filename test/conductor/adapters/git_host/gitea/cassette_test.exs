defmodule Conductor.Adapters.GitHost.Gitea.CassetteTest do
  # dendral/conductor#127: the address filter changes each decoded string of a recorded answer, and a recording that
  # still holds an address or a token after the filters fails and names its cassette.
  use ExUnit.Case, async: true

  alias Conductor.Adapters.GitHost.Gitea.Cassette
  alias ReqCassette.Filter

  defp answer(body_json), do: %{"status" => 200, "headers" => %{}, "body_json" => body_json}

  defp interaction(body_json) do
    %{
      "request" => %{
        "method" => "GET",
        "uri" => "http://gitea/api/v1/x",
        "headers" => %{},
        "body" => ""
      },
      "response" => answer(body_json)
    }
  end

  describe "filter_response/1" do
    test "changes an address that an escape stands before" do
      assert Cassette.filter_response(answer(["\nalice@example.org"])) ==
               answer(["\nuser@example.com"])
    end

    test "keeps an escape that looks like an address, and changes the other address" do
      assert Cassette.filter_response(answer(%{"a" => ["\n@PHOENIX.md bob@example.org"]})) ==
               answer(%{"a" => ["\n@PHOENIX.md user@example.com"]})
    end

    test "changes an address after a unicode escape" do
      assert Cassette.filter_response(answer("éalice@example.org")) == answer("éuser@example.com")
    end
  end

  test "filter_request/1 changes the address in the body, the uri and the query" do
    request = %{
      "uri" => "http://gitea/api/v1/users/alice@example.org",
      "query_string" => "q=alice@example.org",
      "body_json" => %{"email" => "alice@example.org"}
    }

    assert Cassette.filter_request(request) == %{
             "uri" => "http://gitea/api/v1/users/user@example.com",
             "query_string" => "q=user@example.com",
             "body_json" => %{"email" => "user@example.com"}
           }
  end

  describe "a recording" do
    test "that still holds an address after the filters fails, and names its cassette" do
      response = %{
        "status" => 200,
        "headers" => %{"x-from" => ["alice@example.org"]},
        "body" => ""
      }

      error = assert_raise RuntimeError, fn -> Cassette.check!(response, "gitea_some_answer") end

      assert error.message =~ "cassette gitea_some_answer"
      refute error.message =~ "alice@example.org"
    end

    test "whose rule makes a body that is not valid JSON fails, and names its cassette" do
      # req_cassette keeps the old body when a rule on the encoded text breaks the JSON.
      options = Cassette.options("gitea_broken_rule", [{~r/secret/, "\\u"}])

      assert_raise RuntimeError, ~r/cassette gitea_broken_rule/, fn ->
        Filter.apply_filters(interaction(["a secret"]), options)
      end
    end

    test "whose answer holds only the filter's address and redacted tokens passes" do
      recorded =
        Filter.apply_filters(
          interaction(["token=abc123 alice@example.org"]),
          Cassette.options("gitea_clean")
        )

      assert recorded["response"]["body_json"] == ["token=<REDACTED> user@example.com"]
    end
  end
end
