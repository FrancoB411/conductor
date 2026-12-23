defmodule Conductor.Features.Conductor712Test do
  # dendral/conductor#712: the landing page of the public site links each style sheet and script by the digest of its
  # content, so a browser that holds the files of the last release loads each changed file at once.
  # Each release is a real run of `mix site.build` (test/support/built_site.ex). The release with a changed style sheet
  # gives Tailwind an input of its own, which imports assets/css/app.css and adds one rule, so no tracked file changes.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-712.feature"

  # Each build runs `mix docs`.
  @moduletag {:timeout, :timer.minutes(10)}

  alias Conductor.BuiltSite

  @app_css Path.expand("../../assets/css/app.css", __DIR__)
  @nginx Path.expand("../../site/nginx.conf", __DIR__)
  @new_rule ".conductor-712-new-release"

  # The plain assets that a test of another partition builds in the same work tree at any time, such as the one of
  # conductor#46. A digested name holds "-<digest>", so it never matches.
  @plain_assets ~r{\Apriv/static/assets(?:/(?:css|js)(?:/[a-z_]+\.(?:css|js))?)?\z}

  defgiven ~r/^a browser holds the page and the (?:style sheet|assets) of the last release\z/,
           _,
           _ do
    {:ok, %{held: open(BuiltSite.serve())}}
  end

  # Scenario: A release changes the style sheet

  defwhen ~r/^the browser opens the page of a release with a changed style sheet\z/, _, _ do
    {:ok, %{opened: open(BuiltSite.serve(changed_release()))}}
  end

  defthen ~r/^the page links the style sheet at an address that the browser does not hold\z/,
          _,
          %{held: held, opened: opened} do
    assert [sheet] = sheets(opened)
    refute Map.has_key?(held, sheet), "the browser holds #{sheet} of the last release"
    # The scripts did not change, so the browser uses its own copies.
    assert Map.keys(opened) -- Map.keys(held) == [sheet]
    {:ok, %{sheet: sheet}}
  end

  defthen ~r/^that address answers with the new style sheet\z/, _, state do
    assert state.opened[state.sheet] =~ @new_rule
    [old] = sheets(state.held)
    refute state.held[old] =~ @new_rule
  end

  # Scenario: A release changes no style and no script

  defwhen ~r/^the browser opens the page of a release with the same assets\z/, _, _ do
    {:ok, %{opened: open(BuiltSite.serve(release("same")))}}
  end

  defthen ~r/^the page links each asset at the same address as before\z/, _, state do
    assert state.opened == state.held
  end

  # The Success Criteria that no scenario of the Story holds.

  test "each style sheet and script of the page has the digest of its content in its address" do
    folder = BuiltSite.build()
    page = folder |> Path.join("index.html") |> File.read!()
    links = links(page)
    assert Enum.any?(links, &(&1 =~ ".css")) and Enum.any?(links, &(&1 =~ ".js"))

    for link <- links do
      path = URI.parse(link).path

      assert [_, digest] = Regex.run(~r/-([0-9a-f]{32})\.(?:css|js)\z/, path),
             "#{link} has no digest"

      assert File.regular?(Path.join(folder, path)), "the site holds no file at #{link}"

      # The digest is of the content before `mix phx.digest` writes the digested font addresses into the style sheet.
      plain = File.read!(Path.join(folder, String.replace(path, "-" <> digest, "")))
      assert digest == :md5 |> :crypto.hash(plain) |> Base.encode16(case: :lower)
    end
  end

  test "the site serves no manifest and no compressed copy of the digest step" do
    folder = BuiltSite.build()
    refute File.exists?(Path.join(folder, "cache_manifest.json"))
    assert Path.wildcard(Path.join(folder, "**/*.gz")) == []
  end

  test "the build leaves no digested address in the endpoint and no digested file in the work tree" do
    before = MapSet.new(Path.wildcard("priv/static/**"))
    release("clean")

    added =
      for path <- Path.wildcard("priv/static/**"),
          path not in before,
          not (path =~ @plain_assets),
          do: path

    assert added == []
    assert ConductorWeb.Endpoint.static_path("/assets/css/app.css") == "/assets/css/app.css"
  end

  test "a browser asks again for the page at least once an hour" do
    expires = Regex.scan(~r/^\s*expires\s+([^;]+);/m, File.read!(@nginx), capture: :all_but_first)
    assert expires == [["1h"]]
  end

  # A browser on the page of `site`: the address and the body of each style sheet and script that the page links.
  defp open(site) do
    for link <- links(get(site <> "/")), into: %{}, do: {link, get(site <> link)}
  end

  defp links(page) do
    html = LazyHTML.from_document(page)

    (html |> LazyHTML.query(~s(link[rel="stylesheet"])) |> LazyHTML.attribute("href")) ++
      (html |> LazyHTML.query("script[src]") |> LazyHTML.attribute("src"))
  end

  defp sheets(files), do: for({link, _body} <- files, link =~ ".css", do: link)

  defp get(url) do
    response = Req.get!(url, redirect: false, retry: false, decode_body: false)
    assert response.status == 200, "#{url} answers #{response.status}"
    response.body
  end

  # One release: the site in a folder of its own, which the test removes when it ends.
  defp release(name) do
    folder = BuiltSite.build_into("conductor_712_#{name}")
    on_exit(fn -> File.rm_rf!(folder) end)
    folder
  end

  defp changed_release do
    input =
      Path.join(
        Mix.Project.build_path(),
        "conductor_712#{System.get_env("MIX_TEST_PARTITION")}.css"
      )

    File.write!(input, ~s(@import "#{@app_css}";\n#{@new_rule} { color: red; }\n))
    before = Application.fetch_env!(:tailwind, :conductor)

    args =
      for arg <- before[:args],
          do: if(String.starts_with?(arg, "--input="), do: "--input=" <> input, else: arg)

    Application.put_env(:tailwind, :conductor, Keyword.put(before, :args, args))

    try do
      release("changed")
    after
      Application.put_env(:tailwind, :conductor, before)
      File.rm!(input)
    end
  end
end
