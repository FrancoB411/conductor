defmodule Conductor.Adapters.GitHost.Gitea.Cassette do
  @moduledoc """
  Replays a recorded real Gitea answer from `test/cassettes/` (AGENTS.md, "Testing"). The filters keep every token
  out of the file: the `Authorization` header, cookies and any `token=` text. They also change each email address in
  the recorded requests and answers to `user@example.com`, so no file holds personal data.

  The address filter changes each decoded string of a body (`filter_request/1`, `filter_response/1`), not the encoded
  JSON text, as req_cassette's `filter_sensitive_data` does. In the encoded text, an escape such as `\\n` sits next to
  the address: a rule on that text can write a broken escape, and req_cassette then keeps the whole answer as it was,
  with no message (conductor#127). A recording whose answer still holds an address or a token after the filters fails
  and names its cassette (`check!/3`).

  A test replays only, with no network: a request the cassette does not hold fails the test, so no test sends a merge
  to the real Gitea by mistake. To record a cassette once, delete its file and run its test with
  `RECORD_CASSETTES=1` and the Gitea tokens in the environment (`config/runtime.exs`), then check the file.
  """

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin.Route

  @address ~r/[\w.+-]+@[\w-]+(?:\.[\w-]+)+/
  @address_mask "user@example.com"

  # A `token=` rule keeps the encoded text valid JSON, so it can stay a rule on the text.
  @rules [{~r/token=[\w-]+/, "token=<REDACTED>"}]

  @doc "Runs `fun` with the plug of cassette `name`."
  @spec with_cassette(String.t(), (term() -> result)) :: result when result: term()
  def with_cassette(name, fun), do: ReqCassette.with_cassette(name, options(name), fun)

  @doc """
  The req_cassette options of cassette `name`, with `rules` as its `filter_sensitive_data`. req_cassette runs the
  `filter_response` callback only when it records, so a replay never raises.
  """
  @spec options(String.t(), [{Regex.t(), String.t()}]) :: keyword()
  def options(name, rules \\ @rules) do
    [
      cassette_dir: "test/cassettes",
      mode: if(System.get_env("RECORD_CASSETTES") == "1", do: :record, else: :replay),
      # The token header differs between a recording and CI, so a request matches without it.
      match_requests_on: [:method, :uri, :query, :body],
      filter_request_headers: ["authorization", "x-api-key", "cookie"],
      filter_response_headers: ["set-cookie"],
      filter_sensitive_data: rules,
      filter_request: &filter_request/1,
      # req_cassette runs this callback after the `filter_sensitive_data` rules (ReqCassette.Filter.apply_filters/2),
      # so `check!/3` sees a body that a rule kept as it was, and fails the recording.
      filter_response: &(&1 |> filter_response() |> check!(name, rules))
    ]
  end

  @doc """
  Changes each address in each decoded string of the body, the uri and the query of a recorded `request` to
  `user@example.com`. req_cassette runs it on each request of a replay too, so the request matches its recording.
  """
  @spec filter_request(map()) :: map()
  def filter_request(request),
    do: mask_keys(request, ["body_json", "body", "uri", "query_string"])

  @doc "Changes each address in each decoded string of the body of a recorded `response` to `user@example.com`."
  @spec filter_response(map()) :: map()
  def filter_response(response), do: mask_keys(response, ["body_json", "body"])

  @doc """
  Returns `response` when no string of it holds an address other than `user@example.com`, or a match of a rule of
  `rules`. Otherwise it raises, names cassette `name` and the pattern, and leaves the secret out of the message.
  """
  @spec check!(map(), String.t(), [{Regex.t(), String.t()}]) :: map()
  def check!(response, name, rules \\ @rules) do
    left =
      for {pattern, mask} <- [{@address, @address_mask} | rules],
          string <- strings(response),
          [match] <- Regex.scan(pattern, string, capture: :first),
          match != mask,
          uniq: true,
          do: Regex.source(pattern)

    if left != [] do
      raise "cassette #{name}: a recorded answer still holds a match of #{Enum.join(left, ", ")} after the " <>
              "filters; check test/cassettes/#{name}.json and delete it before you commit"
    end

    response
  end

  defp mask_keys(map, keys) do
    Enum.reduce(keys, map, fn key, acc ->
      if Map.has_key?(acc, key), do: Map.update!(acc, key, &mask/1), else: acc
    end)
  end

  defp mask(value) when is_binary(value), do: Regex.replace(@address, value, @address_mask)
  defp mask(value) when is_map(value), do: Map.new(value, fn {key, item} -> {key, mask(item)} end)
  defp mask(value) when is_list(value), do: Enum.map(value, &mask/1)
  defp mask(value), do: value

  defp strings(value) when is_binary(value), do: [value]
  defp strings(value) when is_map(value), do: value |> Map.values() |> Enum.flat_map(&strings/1)
  defp strings(value) when is_list(value), do: Enum.flat_map(value, &strings/1)
  defp strings(_value), do: []

  @doc """
  Runs `fun` with the plug of cassette `name` as the Req.Test stub of the Gitea module. The requests of the calling
  process and the processes it starts go to the stub, not to the Gitea twin (`Conductor.Adapters.GitHost.Gitea.Twin.Route`), so an
  async test can call it.
  """
  @spec with_gitea_stub(String.t(), (-> result)) :: result when result: term()
  def with_gitea_stub(name, fun) do
    with_cassette(name, fn plug ->
      Req.Test.stub(Gitea, plug)
      Route.cassette(fun)
    end)
  end

  @doc """
  Runs `fun` with the Gitea module as the GitHost Adapter, and the plug of cassette `name` in its requests from any
  process, such as the job of a Command. It changes the app's config, so only a test module with `async: false` calls
  it; it puts the old config back after.
  """
  @spec with_gitea(String.t(), (-> result)) :: result when result: term()
  def with_gitea(name, fun) do
    with_cassette(name, fn plug ->
      host = Application.fetch_env!(:conductor, :git_host)
      config = Application.get_env(:conductor, Gitea, [])
      Application.put_env(:conductor, :git_host, Gitea)

      # The cassette holds the real Gitea's url, not the Gitea twin's (Conductor.Adapters.GitHost.Gitea.Twin).
      real_url =
        Application.fetch_env!(:conductor, Conductor.Adapters.GitHost.Gitea.Twin)[:gitea_url]

      Application.put_env(
        :conductor,
        Gitea,
        Keyword.merge(config, req_options: [plug: plug], url: real_url)
      )

      try do
        fun.()
      after
        Application.put_env(:conductor, :git_host, host)
        Application.put_env(:conductor, Gitea, config)
      end
    end)
  end

  @doc """
  Runs `fun` with `size` as the page size of the Gitea module. It changes the app's config, so only a test module with
  `async: false` calls it; it puts the old config back after.
  """
  @spec with_page_size(pos_integer(), (-> result)) :: result when result: term()
  def with_page_size(size, fun) do
    config = Application.get_env(:conductor, Gitea, [])
    Application.put_env(:conductor, Gitea, Keyword.put(config, :page_size, size))

    try do
      fun.()
    after
      Application.put_env(:conductor, Gitea, config)
    end
  end

  @doc """
  Runs `fun` with `bytes` as the archive limit of the Gitea module (conductor#198). It changes the app's config, so only
  a test module with `async: false` calls it; it puts the old config back after.
  """
  @spec with_archive_limit(pos_integer(), (-> result)) :: result when result: term()
  def with_archive_limit(bytes, fun) do
    config = Application.get_env(:conductor, Gitea, [])
    Application.put_env(:conductor, Gitea, Keyword.put(config, :archive_limit, bytes))

    try do
      fun.()
    after
      Application.put_env(:conductor, Gitea, config)
    end
  end

  @doc "The recorded requests of cassette `name`, each as `{method, uri, body}`: a JSON body as its map."
  @spec requests(String.t()) :: [{String.t(), String.t(), map() | String.t() | nil}]
  def requests(name) do
    for %{"request" => request} <- read(name)["interactions"],
        do: {request["method"], request["uri"], request["body_json"] || request["body"]}
  end

  @doc "Cassette `name` as its JSON map."
  @spec read(String.t()) :: map()
  def read(name), do: "test/cassettes/#{name}.json" |> File.read!() |> Jason.decode!()
end
