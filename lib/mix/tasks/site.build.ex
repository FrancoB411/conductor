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

  To preview the site, serve the folder with any static server, such as `python3 -m http.server -d _build/site`, or
  build and run the image of `site/Dockerfile`, as its first lines say.

  **Bound:** one folder, the site, about 8 MB of static files and the Docs, after any number of builds
  (guides/architecture/capacity.md). **Remover:** the task deletes the folder before it writes it again.
  """
  use Mix.Task
  use Conductor.Boundaries.Declare, classify_to: ConductorWeb

  alias ConductorWeb.PublicSite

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

    Mix.Task.run("tailwind", ["conductor", "--minify"])
    Mix.Task.run("esbuild", ["conductor", "--minify"])
    PublicSite.copy_statics(output)
    PublicSite.write_landing(output)

    Mix.Task.rerun("docs", ["--output", docs, "--formatter", "html"])
    PublicSite.Docs.fit(docs)

    Mix.shell().info("The site is in #{output}")
  end
end
