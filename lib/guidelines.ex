defmodule Conductor.Guidelines do
  @moduledoc """
  Compares an app's engineering guidelines with the app template's, so CI says when one drifts (app-template#13).

  The app template holds the one true copy of `engineering-guidelines.md`; every app made from it holds the same
  file. `mix guidelines.check` runs `check/2` in CI.
  """

  @file_name "engineering-guidelines.md"
  @template "dendral/app-template"

  @doc "The guidelines file, at the root of every app."
  def file_name, do: @file_name

  @doc "The repo that holds the one true copy."
  def template, do: @template

  @doc """
  `:ok` when the app's `engineering-guidelines.md` matches the template's, else `{:error, message}` that names the app.

  The app template is its own source and needs no network. Any other app reads the template's copy from Gitea:
  `opts[:server]` (Gitea's root URL), `opts[:token]`, `opts[:ref]` (default `"master"`) and `opts[:req]`.
  """
  def check(app, opts), do: check_copy(app, File.read(@file_name), opts)

  @doc "As `check/2`, for the app's copy as `File.read/1` answers it: `{:ok, text}` or `{:error, reason}`."
  def check_copy(app, {:error, _}, _opts),
    do: {:error, "#{app} has no #{@file_name}: copy #{@template}'s file into #{app}"}

  def check_copy(app, {:ok, copy}, opts) do
    with {:ok, source} <- template_copy(app, copy, opts), do: compare(app, copy, source)
  end

  @doc "`:ok` when `copy` equals `source`, else `{:error, message}` that names `app`."
  def compare(_app, same, same), do: :ok

  def compare(app, _copy, _source),
    do:
      {:error,
       "#{@file_name} of #{app} differs from #{@template}'s: copy #{@template}'s file into #{app}"}

  @doc "The template's copy, read from Gitea's raw file API: `{:ok, text}` or `{:error, message}`."
  def fetch(server, token, opts \\ []) do
    # A bounded wait: one try, ten seconds (engineering-guidelines.md, "Unbounded wait").
    [
      base_url: server,
      url: "/api/v1/repos/#{@template}/raw/#{@file_name}",
      params: [ref: Keyword.get(opts, :ref, "master")],
      headers: [authorization: "token #{token}"],
      retry: false,
      receive_timeout: 10_000,
      decode_body: false
    ]
    |> Keyword.merge(Keyword.get(opts, :req, []))
    |> Req.get()
    |> case do
      {:ok, %{status: 200, body: body}} ->
        {:ok, body}

      # Gitea answers 404, not 403, for a private repo the token may not read.
      {:ok, %{status: status}} when status in [401, 403, 404] ->
        {:error,
         "cannot read #{@template}'s #{@file_name}: Gitea answered #{status}: " <>
           "the file is not on master, or GITEA_TOKEN may not read #{@template}"}

      {:ok, %{status: status}} ->
        {:error, "cannot read #{@template}'s #{@file_name}: Gitea answered #{status}"}

      {:error, error} ->
        {:error, "cannot read #{@template}'s #{@file_name}: #{Exception.message(error)}"}
    end
  end

  defp template_copy(@template, copy, _opts), do: {:ok, copy}
  # A missing input gives no verdict, never a pass.
  defp template_copy(app, _copy, opts) do
    if opts[:server],
      do: fetch(opts[:server], opts[:token], opts),
      else:
        {:error,
         "no Gitea server to read #{@template}'s #{@file_name} from: no verdict for #{app}"}
  end
end
