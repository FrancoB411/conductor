defmodule ConductorWeb.StartPages do
  @moduledoc """
  Saves the start page (conductor#363) in each theme, `dark` and `light`, as the real LiveView draws it
  (`ConductorWeb.StartLive.render/1`), with the app's stylesheet. The page reads no data, so the themes are its only
  states. `test/visual/start.spec.mjs` takes the pictures at 1440 px and 390 px; the static server of
  `test/visual/serve.mjs` serves the pages next to the story pages of `Conductor.StoryPages`.
  """

  alias ConductorWeb.StartLive
  alias Phoenix.LiveView.Socket
  alias Phoenix.LiveViewTest

  @themes ~w(dark light)

  @doc "The folder of the saved pages: the folder of the story pages (`Conductor.StoryPages.out/0`)."
  def out, do: Path.expand("../visual/out/stories", __DIR__)

  @doc "Saves the page of each theme as `start-<theme>.html`, and writes `start.json`, the list of the pages."
  def save do
    css = Path.join(out(), "assets/css/app.css")
    File.mkdir_p!(Path.dirname(css))
    File.cp!(Path.expand("../../priv/static/assets/css/app.css", __DIR__), css)

    {:ok, socket} = StartLive.mount(%{}, %{}, %Socket{})

    body =
      socket.assigns
      |> Map.put(:__changed__, nil)
      |> StartLive.render()
      |> LiveViewTest.rendered_to_string()
      |> show_still()

    pages =
      for theme <- @themes do
        file = "start-#{theme}.html"
        File.write!(Path.join(out(), file), page(body, theme))
        %{theme: theme, file: file}
      end

    index = %{pages: pages}
    File.write!(Path.join(out(), "start.json"), Jason.encode!(index))
    index
  end

  # The saved page runs no script, so its hero scene shows the still picture of the motion's first frame, as a browser
  # does under reduced motion (assets/js/landing/hero-choice.js, conductor#387).
  defp show_still(body) do
    body
    |> String.replace(~s(class="study-scene ), ~s(data-still data-ready class="study-scene ),
      global: false
    )
    |> String.replace(~r/data-src="([^"]+)"/, ~S(src="\1" data-src="\1"))
  end

  defp page(body, theme) do
    """
    <!DOCTYPE html>
    <html lang="en" data-theme="#{theme}">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title>Conductor</title>
        <link rel="stylesheet" href="/assets/css/app.css" />
      </head>
      <body>#{body}</body>
    </html>
    """
  end
end
