defmodule Conductor.ExampleClientTest do
  use ExUnit.Case, async: true

  alias Conductor.ExampleClient

  # Replays test/cassettes/gitea_version.json; no network in CI.
  # First recording: delete the file, run `mix test` once with a live read-only
  # call, check the file holds no Authorization header, token or personal data,
  # and commit it. See AGENTS.md, "Testing".
  test "reads the version from a recorded response" do
    ReqCassette.with_cassette(
      "gitea_version",
      [
        cassette_dir: "test/cassettes",
        filter_request_headers: ["authorization", "x-api-key", "cookie"],
        filter_response_headers: ["set-cookie"],
        filter_sensitive_data: [{~r/token=[\w-]+/, "token=<REDACTED>"}]
      ],
      fn plug ->
        assert ExampleClient.version("http://127.0.0.1:3000", plug: plug) =~ ~r/^\d+\.\d+/
      end
    )
  end
end
