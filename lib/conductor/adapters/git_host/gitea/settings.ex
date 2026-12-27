defmodule Conductor.Adapters.GitHost.Gitea.Settings do
  @moduledoc """
  Reads the config of the Gitea Adapter (`config :conductor, Conductor.Adapters.GitHost.Gitea`), and builds the
  addresses that come from it. `Conductor.Adapters.GitHost.Gitea` lists each setting.
  """

  alias Conductor.Adapters.GitHost.Gitea

  @doc "The setting `key` of the config, or nil when it is not set."
  @spec setting(atom()) :: term()
  def setting(key), do: Application.get_env(:conductor, Gitea, [])[key]

  @doc """
  The address of a page of Gitea that `path` names, such as `/<org>/<repo>/milestone/<n>`: the public url completes it,
  so the Owner opens it from any device (conductor#505).
  """
  @spec page(String.t()) :: String.t()
  def page(path), do: public_url() |> URI.merge(path) |> URI.to_string()

  # The address that the Owner opens Gitea at: `public_url` of config, or `url` when config names none, as on a
  # machine that reaches Gitea at one address.
  defp public_url, do: setting(:public_url) || setting(:url)

  @doc """
  The headers that name the public host of Gitea and its scheme, for each request (conductor#505). Conductor calls Gitea
  at `url`, which opens only on the workstation. Gitea, with `PUBLIC_URL_DETECTION=auto`, builds each link of its answer
  from the request's `Host` and `X-Forwarded-Proto`. So each link, such as `html_url`, names the public host. With no
  public url in config, the request has no such header.
  """
  @spec public_host() :: [{String.t(), String.t()}]
  def public_host do
    case setting(:public_url) do
      nil ->
        []

      url ->
        %URI{scheme: scheme, authority: authority} = URI.parse(url)
        [{"host", authority}, {"x-forwarded-proto", scheme}]
    end
  end

  @doc "The text `name`, such as the title of a milestone, as one part of a path."
  @spec path_part(String.t()) :: String.t()
  def path_part(name), do: URI.encode(name, &URI.char_unreserved?/1)
end
