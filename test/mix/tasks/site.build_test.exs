defmodule Mix.Tasks.Site.BuildTest do
  # dendral/conductor#375: the landing page of the public site holds no debug markup of dev, the `data-phx-loc`
  # attributes and the HEEx annotation comments, as `site/Dockerfile` builds it in an env with no debug annotations,
  # and the build reads no secret, as `mix site.build` reads no runtime config.
  use ExUnit.Case, async: false

  alias Conductor.BuiltSite

  # The build runs `mix docs`.
  @moduletag {:timeout, :timer.minutes(10)}

  @dockerfile Path.expand("../../../site/Dockerfile", __DIR__)
  @config Path.expand("../../../config/config.exs", __DIR__)

  test "the built landing page holds no debug attribute and no HEEx annotation" do
    page = File.read!(Path.join(BuiltSite.build(), "index.html"))

    refute page =~ "data-phx-loc"
    refute page =~ "<!-- <"
    refute page =~ "<!-- @caller"
  end

  test "site/Dockerfile builds the site in an env that renders no debug markup" do
    [env] = Regex.run(~r/^ENV MIX_ENV="(\w+)"/m, File.read!(@dockerfile), capture: :all_but_first)

    assert env != "dev", "site/Dockerfile builds the site in dev, whose pages hold debug markup"

    live_view =
      @config
      |> Config.Reader.read!(env: String.to_existing_atom(env))
      |> get_in([:phoenix_live_view])

    refute live_view[:debug_heex_annotations], "the #{env} config renders HEEx annotations"
    refute live_view[:debug_attributes], "the #{env} config renders data-phx-loc"
  end

  test "mix site.build reads no runtime config, so a prod build needs no secret" do
    refute "app.config" in Mix.Task.requirements(Mix.Tasks.Site.Build)
    refute "app.start" in Mix.Task.requirements(Mix.Tasks.Site.Build)
  end
end
