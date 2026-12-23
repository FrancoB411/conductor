defmodule ConductorWeb.PublicSite do
  @moduledoc """
  The landing page and the static files of the public site of conductor.dendral.net (conductor#375), which
  `mix site.build` writes into one folder. The page is the one that the app shows at `/landing`: the same template, the
  same root layout and the same assigns (`ConductorWeb.LandingPage.public_assigns/0`), with its Docs links to `/docs/`
  and its preview card (conductor#420). It links each style sheet and script by the digest of its content
  (conductor#712).
  `ConductorWeb.PublicSite.Docs` fits the Docs of the site to its content security policy.

  **Bound:** one folder, about 11 MB: the static files of the app and the Docs, after any number of builds
  (guides/architecture/capacity.md): `mix site.build` empties the folder before each build.

  **Remover:** `mix site.build` deletes the folder before it writes it again. `_build/site`, the default folder, goes
  with `_build`.
  """

  alias ConductorWeb.{Endpoint, LandingPage, Layouts, PageHTML}
  alias ConductorWeb.PublicSite.Digests

  @doc """
  Writes the landing page to `index.html` of `output`. The template reads the static paths of the endpoint, so the
  endpoint runs, with no server.

  `mix phx.digest` ran on `output` before, so the page links each style sheet and script by its digest
  (`ConductorWeb.PublicSite.Digests`). The assigns keep the plain address of the hero picture.
  """
  # `output` is the folder of the site that `mix site.build` writes in the work tree, never a path from a Card or a user,
  # so Sobelow's traversal finding does not apply.
  # sobelow_skip ["Traversal.FileModule"]
  @spec write_landing(Path.t()) :: :ok
  def write_landing(output) do
    {:ok, _apps} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Endpoint), do: {:ok, _pid} = Endpoint.start_link()

    assigns = [{:layout, {Layouts, "root"}} | LandingPage.public_assigns()]

    page =
      Digests.render(output, fn ->
        Phoenix.Template.render_to_string(PageHTML, "home", "html", assigns)
      end)

    File.write!(Path.join(output, "index.html"), page)
  end

  @doc """
  Copies the static files of the app (`ConductorWeb.static_paths/0`) into `output`: the stylesheet and the scripts, the
  fonts, the pictures and the icons.
  """
  # `output` is the folder of the site that `mix site.build` writes in the work tree, never a path from a Card or a user,
  # so Sobelow's traversal finding does not apply.
  # sobelow_skip ["Traversal.FileModule"]
  @spec copy_statics(Path.t()) :: :ok
  def copy_statics(output) do
    statics = Application.app_dir(:conductor, "priv/static")

    for path <- ConductorWeb.static_paths(), File.exists?(Path.join(statics, path)) do
      File.cp_r!(Path.join(statics, path), Path.join(output, path))
    end

    :ok
  end
end
