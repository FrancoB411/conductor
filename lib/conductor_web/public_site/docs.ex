defmodule ConductorWeb.PublicSite.Docs do
  @moduledoc """
  Fits the Docs that `mix docs` writes to the content security policy of the public site (conductor#375), the one of the
  app's pages: `default-src 'self'; img-src 'self' data:`. It changes three things that ExDoc writes and that the
  policy blocks:

  - It moves the one inline script of each Docs page to a file of `dist/`.
  - It drops the `style="text-align: left;"` of a table cell, as the stylesheet of ExDoc already aligns each cell left.
  - It moves the inline style of the screen reader's announcer, which the script of ExDoc adds to each page, to the
    stylesheet of ExDoc.

  It also writes the `docs_config.js` that each Docs page loads, with no version menu.
  `test/features/conductor_375_test.exs` fails on any other inline script or style, as a browser loads the site.

  **Bound:** one script file for each inline script that differs, one in ExDoc 0.40, and one `docs_config.js`, in the
  folder of the Docs that `mix docs` writes, after any number of builds (guides/architecture/capacity.md).

  **Remover:** `mix site.build` deletes the whole folder of the site before each build.
  """

  @announcer ~s( style="${this.style}")
  @announcer_css "#swup-announcer{position:absolute;top:0;left:0;clip:rect(0 0 0 0);clip-path:inset(50%);" <>
                   "overflow:hidden;white-space:nowrap;word-wrap:normal;width:1px;height:1px}"

  # `docs` is the folder that `mix docs` writes in the work tree, and each path comes from a wildcard of it, never
  # from a Card or a user, so Sobelow's traversal finding does not apply.
  # sobelow_skip ["Traversal.FileModule"]
  @doc "Fits the Docs in the folder `docs`."
  @spec fit(Path.t()) :: :ok
  def fit(docs) do
    File.write!(
      Path.join(docs, "docs_config.js"),
      "// No version menu: the site serves one version of the Docs.\n"
    )

    for page <- Path.wildcard(Path.join(docs, "*.html")),
        do: File.write!(page, page |> File.read!() |> fit_page(docs))

    move_announcer_style(docs)
  end

  defp fit_page(html, docs),
    do: html |> String.replace(~s( style="text-align: left;"), "") |> move_inline_scripts(docs)

  # `docs` is the folder that `mix docs` writes in the work tree, and each path comes from a wildcard of it, never
  # from a Card or a user, so Sobelow's traversal finding does not apply.
  # sobelow_skip ["Traversal.FileModule"]
  defp move_announcer_style(docs) do
    for script <- Path.wildcard(Path.join(docs, "dist/html-*.js")),
        do: File.write!(script, script |> File.read!() |> String.replace(@announcer, ""))

    for sheet <- Path.wildcard(Path.join(docs, "dist/html-*.css")),
        do: File.write!(sheet, File.read!(sheet) <> "\n" <> @announcer_css <> "\n")

    :ok
  end

  # Each <script> with no attributes becomes a file of dist/, named by a hash of its text, and the page loads that file
  # at the same place, so the script still runs before the rest of the page. `docs` is the folder that `mix docs` writes
  # in the work tree, never a path from a Card or a user, so Sobelow's traversal finding does not apply.
  # sobelow_skip ["Traversal.FileModule"]
  defp move_inline_scripts(html, docs) do
    Regex.replace(~r{<script>(.*?)</script>}s, html, fn _whole, source ->
      hash = :sha256 |> :crypto.hash(source) |> Base.encode16(case: :lower) |> binary_part(0, 12)
      name = "dist/inline-#{hash}.js"
      File.write!(Path.join(docs, name), source)
      ~s(<script src="#{name}"></script>)
    end)
  end
end
