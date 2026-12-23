defmodule Mix.Tasks.Site.Build do
  @shortdoc "Builds the public site, the landing page and the Docs, as static files"
  @moduledoc """
  Builds the public site of conductor.dendral.net (conductor#375) into one folder of static files, which nginx serves
  with `site/nginx.conf`:

      mix site.build                  # into _build/site
      mix site.build --output <path>

  The folder holds the landing page, `index.html`, the static files of the app (`ConductorWeb.PublicSite`), and the
  Docs at `docs/`, as `mix docs` writes them and as `ConductorWeb.PublicSite.Docs` fits them to the site's content
  security policy.

  The landing page links each style sheet and script by an address that holds the digest of its content
  (conductor#712). So a changed file has a new address, and the browser of a returning visitor loads it at once. An
  unchanged file keeps its address, and the browser uses its copy. The task digests the files in the folder of the
  site, so the work tree gets no digested file.

  **Known limit:** `mix phx.digest` takes the digest of a style sheet before it writes the font addresses into it. So a
  release that changes a font file and no style keeps the address of the style sheet. Give a changed font a new name.

  To preview the site, serve the folder with any static server, such as `python3 -m http.server -d _build/site`, or
  build and run the image of `site/Dockerfile`, as its first lines say.

  **Bound:** one folder, the site, about 11 MB of static files and the Docs, after any number of builds
  (guides/architecture/capacity.md). **Remover:** the task deletes the folder before it writes it again.
  """
  use Mix.Task
  use Conductor.Boundaries.Declare, classify_to: ConductorWeb

  alias ConductorWeb.{Endpoint, PublicSite}

  # The task reads the config of the env and no runtime config: so `MIX_ENV=prod mix site.build`, as `site/Dockerfile`
  # runs it, needs no secret of a production start.
  @requirements ["compile"]

  @impl true
  def run(args) do
    {opts, _rest} = OptionParser.parse!(args, strict: [output: :string])
    output = Path.expand(opts[:output] || "_build/site")
    docs = Path.join(output, "docs")

    File.rm_rf!(output)
    File.mkdir_p!(output)

    # `rerun`, so each build in one test run makes its own assets.
    Mix.Task.rerun("tailwind", ["conductor", "--minify"])
    Mix.Task.rerun("esbuild", ["conductor", "--minify"])
    PublicSite.copy_statics(output)
    Mix.Task.rerun("phx.digest", [output, "--no-compile"])
    start_endpoint()
    PublicSite.write_landing(output)

    Mix.Task.rerun("docs", ["--output", docs, "--formatter", "html"])
    PublicSite.Docs.fit(docs)

    Mix.shell().info("The site is in #{output}")
  end

  # The landing page reads the static paths of the endpoint, so the endpoint runs, with no server.
  defp start_endpoint do
    {:ok, _apps} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Endpoint), do: {:ok, _pid} = Endpoint.start_link()
  end
end
