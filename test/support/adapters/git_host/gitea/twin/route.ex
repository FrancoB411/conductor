defmodule Conductor.Adapters.GitHost.Gitea.Twin.Route do
  @moduledoc """
  The Req adapter of the Gitea Adapter in the tests (`req_options` in config/test.exs). It sends each request over
  HTTP to the Gitea twin, at the Gitea Adapter's `url` (`Conductor.Adapters.GitHost.Gitea.Twin`). A contract test that replays a
  recorded real answer (`Conductor.Adapters.GitHost.Gitea.Cassette.with_gitea_stub/2`) runs in `cassette/1`: the requests
  of that process, and of the processes it starts, go to its `Req.Test` stub instead, at the real Gitea's url. So the contract tests stay
  `async: true`, and no other test needs any setup to reach the twin.
  """

  alias Conductor.Adapters.GitHost.Gitea

  @doc "Runs `fun` with the requests of the calling process, and of the processes it starts, on its `Req.Test` stub."
  @spec cassette((-> result)) :: result when result: term()
  def cassette(fun) do
    Process.put(__MODULE__, :cassette)

    try do
      fun.()
    after
      Process.delete(__MODULE__)
    end
  end

  @doc "Runs one request of the Gitea Adapter: on the `Req.Test` stub of a marked process, else over HTTP."
  @spec run(Req.Request.t()) :: {Req.Request.t(), Req.Response.t() | Exception.t()}
  def run(request) do
    if Enum.any?([self() | Process.get(:"$callers", [])], &cassette?/1),
      do: Req.Plug.run(to_cassette(request)),
      else: Req.Finch.run(request)
  end

  # A cassette holds the real Gitea's url: the request goes to that url, on the test's Req.Test stub.
  defp to_cassette(request) do
    gitea =
      URI.parse(
        Application.fetch_env!(:conductor, Conductor.Adapters.GitHost.Gitea.Twin)[:gitea_url]
      )

    url = %{request.url | scheme: gitea.scheme, host: gitea.host, port: gitea.port}
    %{request | url: url, options: Map.put(request.options, :plug, {Req.Test, Gitea})}
  end

  defp cassette?(pid) when pid == self(), do: Process.get(__MODULE__) == :cassette

  defp cassette?(pid) do
    case Process.info(pid, :dictionary) do
      {:dictionary, dictionary} -> dictionary[__MODULE__] == :cassette
      nil -> false
    end
  end
end
