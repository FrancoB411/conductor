defmodule Conductor.ExampleClient do
  @moduledoc """
  Example of code that reads an outside service. Delete it when the app has a real client.
  Its test replays a recorded response (test/example_client_test.exs).
  """

  @doc "Reads the Gitea version. Pass `plug:`/`req_options` from the test to wrap a cassette."
  @spec version(String.t(), keyword()) :: String.t()
  def version(base_url, req_options \\ []) do
    [base_url: base_url, retry: false]
    |> Keyword.merge(req_options)
    |> Req.new()
    |> Req.get!(url: "/api/v1/version")
    |> Map.fetch!(:body)
    |> Map.fetch!("version")
  end
end
