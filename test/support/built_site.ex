defmodule Conductor.BuiltSite do
  @moduledoc """
  The public site of conductor.dendral.net in a test (conductor#375): `build/0` runs `mix site.build` once in a test
  run, and `serve/0` serves the built folder on a free port of 127.0.0.1 as `site/nginx.conf` tells nginx to. The
  server is a plain static server: it sets each `add_header` of `site/nginx.conf`, answers a file of the folder, answers
  a folder that ends in `/` with its `index.html`, sends a folder with no `/` on to the same path with `/`, and answers
  404 to each other path. So a test sees the headers and the paths of the real site, with no nginx on the host.
  """

  @behaviour Plug

  import ExUnit.Callbacks, only: [start_supervised!: 1]
  import ExUnit.CaptureIO, only: [capture_io: 1, capture_io: 2]
  import Plug.Conn

  @nginx Path.expand("../../site/nginx.conf", __DIR__)

  @doc "The folder of the built site. The first call of a test run builds it; later calls reuse it."
  @spec build() :: Path.t()
  def build do
    :global.trans({__MODULE__, :build}, fn ->
      :persistent_term.get(__MODULE__, nil) || build_once()
    end)
  end

  defp build_once do
    # One folder for each checkout and partition, in the checkout's own build folder (conductor#456): the Engineers
    # share the workstation's /tmp, where a folder of another Card user with the same name stopped the build.
    folder = Path.join(Mix.Project.build_path(), "site#{System.get_env("MIX_TEST_PARTITION")}")

    capture_io(:stderr, fn ->
      capture_io(fn -> Mix.Task.rerun("site.build", ["--output", folder]) end)
    end)

    :persistent_term.put(__MODULE__, folder)
    folder
  end

  @doc "Builds the site, serves it on a free port for the running test, and returns its address."
  @spec serve() :: String.t()
  def serve do
    server =
      start_supervised!(
        {Bandit, plug: {__MODULE__, build()}, ip: :loopback, port: 0, startup_log: false}
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    "http://127.0.0.1:#{port}"
  end

  @doc "Fetches the page at `url`, as a chat app does with no script, and returns its document (conductor#420)."
  @spec head(String.t()) :: LazyHTML.t()
  def head(url) do
    response = Req.get!(url, retry: false)
    200 = response.status
    LazyHTML.from_document(response.body)
  end

  @doc """
  The `content` of the one meta tag of the head of `document` whose `key` attribute is `name`, such as
  `meta(document, "property", "og:image")`, or nil when the head has none.
  """
  @spec meta(LazyHTML.t(), String.t(), String.t()) :: String.t() | nil
  def meta(document, key, name) do
    case document
         |> LazyHTML.query(~s(head meta[#{key}="#{name}"]))
         |> LazyHTML.attribute("content") do
      [value] -> value
      [] -> nil
    end
  end

  @doc "The headers that `site/nginx.conf` adds to each answer: `add_header <name> \"<value>\" always;`."
  @spec headers() :: [{String.t(), String.t()}]
  def headers do
    for [_, name, value] <-
          Regex.scan(~r/^\s*add_header\s+(\S+)\s+"([^"]*)"/m, File.read!(@nginx)),
        do: {String.downcase(name), value}
  end

  @impl Plug
  def init(folder), do: folder

  @impl Plug
  def call(conn, folder) do
    conn =
      Enum.reduce(headers(), conn, fn {name, value}, conn ->
        put_resp_header(conn, name, value)
      end)

    if ".." in conn.path_info,
      do: send_resp(conn, 404, ""),
      else: answer(conn, Path.join([folder | conn.path_info]))
  end

  defp answer(conn, path) do
    index = Path.join(path, "index.html")

    cond do
      File.regular?(path) ->
        send_path(conn, path)

      File.regular?(index) and String.ends_with?(conn.request_path, "/") ->
        send_path(conn, index)

      File.dir?(path) ->
        conn |> put_resp_header("location", conn.request_path <> "/") |> send_resp(301, "")

      true ->
        send_resp(conn, 404, "")
    end
  end

  defp send_path(conn, path),
    do: conn |> put_resp_content_type(MIME.from_path(path)) |> send_file(200, path)
end
