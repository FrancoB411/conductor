defmodule ConductorWeb.PublicSite.Digests do
  @moduledoc """
  Gives the endpoint the digested addresses of the public site while the landing page renders (conductor#712).
  `mix site.build` runs `mix phx.digest` on the folder of the site first, which writes a manifest there. With that
  manifest, each `~p` of the templates gives a digested address, as in the app in prod.

  **Bound:** no file stays: the site needs neither the manifest nor the `.gz` copies of `mix phx.digest`, as nginx serves
  the plain files. **Remover:** `render/2` deletes them (guides/architecture/capacity.md).
  """

  alias ConductorWeb.Endpoint

  @doc "Starts the endpoint, with no server, when it does not run: `~p` reads its static paths."
  @spec start_endpoint() :: :ok
  def start_endpoint do
    {:ok, _apps} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Endpoint), do: {:ok, _pid} = Endpoint.start_link()
    :ok
  end

  @doc """
  Runs `render` with the manifest of the folder `output`, and returns its result. The endpoint runs already
  (`start_endpoint/0`). Then the function gives the endpoint its own config back, and deletes the manifest and the `.gz` copies.
  """
  # `output` is the folder of the site that `mix site.build` writes in the work tree, never a path from a Card or a user,
  # so Sobelow's traversal finding does not apply.
  # sobelow_skip ["Traversal.FileModule"]
  @spec render(Path.t(), (-> String.t())) :: String.t()
  def render(output, render) do
    manifest = Path.join(output, "cache_manifest.json")
    config = Application.get_env(:conductor, Endpoint, [])
    # Phoenix reads a manifest by its path from the folder of the app.
    inner = Path.relative_to(manifest, Application.app_dir(:conductor), force: true)
    configure(Keyword.put(config, :cache_static_manifest, inner))

    try do
      render.()
    after
      configure(Keyword.put_new(config, :cache_static_manifest, nil))
      Enum.each([manifest | Path.wildcard(Path.join(output, "**/*.gz"))], &File.rm!/1)
    end
  end

  defp configure(config), do: Endpoint.config_change([{Endpoint, config}], [])
end
