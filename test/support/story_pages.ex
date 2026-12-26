defmodule Conductor.StoryPages do
  @moduledoc """
  Saves the pages of the Phoenix Storybook as the test env draws them (conductor#248), with the stylesheets they load,
  so a browser opens them with no server of Conductor: the static server of `test/visual/serve.mjs` serves them.

  For each component of `test/visual/designs/README.md` ("Components", "Other components of the pages" and
  "Components of the Engineers panel") it saves the story page, which holds all the
  states of its part, and the page of each state alone. `index.json` lists both: `pages` for the visual test
  (`test/visual/stories.spec.mjs`) and `states` for the pictures of `test/visual/shoot.mjs`.
  """

  alias Conductor.DesignValues
  alias Phoenix.ConnTest

  @doc """
  Loads each module of Conductor, one at a time in the order of their names. `test/test_helper.exs` calls it before
  the first test, and `test/visual/stories.exs` before it saves the pages.

  The code of a state on a story page lists its attributes in the order of their atoms. The VM makes an atom when it
  first loads a module that names it. Without this load, the test that runs first decides the order. Then the code of
  a state such as `top_bar` public changes from run to run (conductor#582). After it, the order changes only with
  the code. A map inside an attribute, such as `info` of `measure`, needs no such order: `save/0` prints its keys
  sorted.
  """
  def load_modules do
    for module <- Enum.sort(Application.spec(:conductor, :modules)),
        do: Code.ensure_loaded!(module)

    :ok
  end

  @doc "The folder of the saved pages."
  def out, do: Path.expand("../visual/out/stories", __DIR__)

  @doc """
  Saves every story page and every state into `out/0`, and returns the index that it writes there.

  The code of each state prints the keys of each map sorted. The VM keeps them in the order in which it made their
  atoms, so a new module with no change of the page changed the pictures of `measure` and `measure_info`
  (conductor#670).
  """
  def save do
    inspect_fun = Inspect.Opts.default_inspect_fun()
    Inspect.Opts.default_inspect_fun(&inspect_sorted/2)

    try do
      save_pages()
    after
      Inspect.Opts.default_inspect_fun(inspect_fun)
    end
  end

  defp inspect_sorted(term, opts) do
    custom = Keyword.put(opts.custom_options, :sort_maps, true)
    Inspect.inspect(term, %{opts | custom_options: custom})
  end

  defp save_pages do
    File.rm_rf!(out())

    stories =
      for %{story: story, states: states} <- DesignValues.stories(), do: {name(story), states}

    pages = for {name, _states} <- stories, do: save_story(name)

    states = for {name, states} <- stories, state <- states, do: save_state(name, state)

    index = %{pages: pages, states: states}
    File.write!(Path.join(out(), "index.json"), Jason.encode!(index))
    index
  end

  defp save_state(name, state) do
    file = "#{name}-#{state}.html"
    save_page("/storybook/iframe/screen/#{name}?variation_id=#{state}", file)
    %{story: name, state: state, file: file}
  end

  # The parts of the Engineers panel take a picture in the light theme too, and their pages must not scroll sideways
  # (conductor#453).
  defp save_story(name) do
    themed? = Enum.any?(DesignValues.lane_components(), &(name(&1.story) == name))
    save_page("/storybook/screen/#{name}", "#{name}.html")

    %{
      story: name,
      file: "#{name}.html",
      target: "#story-variations-storybook_screen_#{name}",
      themes: if(themed?, do: ["dark", "light"], else: ["dark"]),
      no_side_scroll: themed?
    }
  end

  @doc """
  The count of the tests of `stories.spec.mjs` at one width, for the `pages` of the index: one for each page and theme
  (the parts of the Engineers panel take the light theme too, conductor#453).
  """
  def tests(pages), do: pages |> Enum.map(&length(&1.themes)) |> Enum.sum()

  # storybook/screen/lane.story.exs is the story "lane".
  defp name(story), do: Path.basename(story, ".story.exs")

  defp save_page(path, file) do
    html = get(path)

    # The stylesheets of the page: Storybook's own, and the app's (an @import of the page's style element).
    for [href] <-
          Regex.scan(~r{(?:href="|@import ")(/[^"?]+\.css)}, html, capture: :all_but_first),
        do: write(href, get(href))

    write("/" <> file, html)
  end

  defp get(path) do
    conn =
      ConnTest.dispatch(ConnTest.build_conn(), ConductorWeb.Endpoint, :get, path)

    200 = conn.status
    conn.resp_body
  end

  defp write(path, body) do
    file = Path.join(out(), path)
    File.mkdir_p!(Path.dirname(file))
    File.write!(file, body)
  end
end
