defmodule Conductor.Adapters.GitHost.Gitea.Twin.Route do
  @moduledoc """
  The Req adapter of the Gitea Adapter in the tests (`req_options` in config/test.exs). It sends each request over
  HTTP to the Gitea twin, at the Gitea Adapter's `url` (`Conductor.Adapters.GitHost.Gitea.Twin`). A contract test that replays a
  recorded real answer (`Conductor.Adapters.GitHost.Gitea.Cassette.with_gitea_stub/2`) runs in `cassette/1`: the requests
  of that process, and of the processes it starts, go to its `Req.Test` stub instead, at the real Gitea's url. So the contract tests stay
  `async: true`, and no other test needs any setup to reach the twin. A request of a process with a test org
  (`Conductor.Adapters.GitHost.Gitea.Twin.new_org/0`) names that org in the header `x-gitea-twin-org`.
  """

  alias Conductor.Adapters.GitHost.Gitea

  @header "x-gitea-twin-org"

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

  @doc "Makes `org` the test org of the calling process and of the processes it starts (`Twin.new_org/0`)."
  @spec use_org(String.t()) :: :ok
  def use_org(org) do
    Process.put({__MODULE__, :org}, org)
    :ok
  end

  @doc "The test org of the calling process, or of the process that started it; nil when it has none."
  @spec test_org() :: String.t() | nil
  def test_org, do: from_process({__MODULE__, :org})

  @doc "The header that names the test org of the calling process to the twin; [] when it has none."
  @spec headers() :: [{String.t(), String.t()}]
  def headers, do: if(org = test_org(), do: [{@header, org}], else: [])

  @doc "The test org that a call to the twin names in its header, or nil."
  @spec org_of(Plug.Conn.t()) :: String.t() | nil
  def org_of(conn), do: conn |> Plug.Conn.get_req_header(@header) |> List.first()

  @doc "Runs one request of the Gitea Adapter: on the `Req.Test` stub of a marked process, else over HTTP."
  @spec run(Req.Request.t()) :: {Req.Request.t(), Req.Response.t() | Exception.t()}
  def run(request) do
    if from_process(__MODULE__) == :cassette,
      do: Req.Plug.run(to_cassette(request)),
      else: request |> Req.Request.put_headers(headers()) |> Req.Finch.run()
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

  # The value of `key` in the dictionary of the calling process, or of the first process that started it.
  defp from_process(key) do
    Enum.find_value([self() | Process.get(:"$callers", [])], fn
      pid when pid == self() ->
        Process.get(key)

      pid ->
        case Process.info(pid, :dictionary) do
          {:dictionary, dictionary} -> dictionary[key]
          nil -> nil
        end
    end)
  end
end
