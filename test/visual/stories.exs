# Saves each story state of the Storybook (designs/README.md, "Components"; conductor#248) as the Storybook draws it,
# with the stylesheets it loads, into test/visual/out/stories/ (not in git). ../shoot.mjs then takes its pictures.
#
# Run from the repo root, after `mix tailwind conductor`: `MIX_ENV=test mix run test/visual/stories.exs`. The test env
# serves the Storybook through the endpoint, with no server and no work of Conductor's own.
alias Conductor.DesignValues

out = Path.expand("out/stories", __DIR__)
File.rm_rf!(out)

get = fn path ->
  conn =
    Phoenix.ConnTest.dispatch(Phoenix.ConnTest.build_conn(), ConductorWeb.Endpoint, :get, path)

  200 = conn.status
  conn.resp_body
end

save = fn path, body ->
  file = Path.join(out, path |> URI.parse() |> Map.fetch!(:path))
  File.mkdir_p!(Path.dirname(file))
  File.write!(file, body)
end

pages =
  for %{story: story, states: states} <- DesignValues.components(), state <- states do
    name = Path.basename(story, ".story.exs")
    html = get.("/storybook/iframe/screen/#{name}?variation_id=#{state}")

    # The stylesheets of the page: Storybook's own, and the app's (an @import of the page's style element).
    for [href] <-
          Regex.scan(~r{(?:href="|@import ")(/[^"?]+\.css)}, html, capture: :all_but_first),
        do: save.(href, get.(href))

    save.("/#{name}-#{state}.html", html)
    %{story: name, state: state, file: "#{name}-#{state}.html"}
  end

File.write!(Path.join(out, "index.json"), Jason.encode!(pages))
IO.puts("#{length(pages)} story states in #{out}")
