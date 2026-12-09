defmodule Conductor.Features.Conductor377Test do
  # dendral/conductor#377: in prod, `~p` gives each icon link of the root layout the digested name of its file, such as
  # /icon-<digest>.svg?vsn=d, and Conductor must serve that name. The test runs `mix phx.digest` as the build of a
  # Deploy does, into a folder of its own, copies the digested icon files into priv/static (.gitignore ignores each
  # digested name), and points the Endpoint at the cache manifest. Then it opens each page through the real Endpoint
  # and loads each icon link. It removes the copies and the manifest when it ends.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-377.feature"

  import Phoenix.ConnTest

  alias ConductorWeb.Endpoint
  alias Phoenix.Config
  alias Phoenix.Endpoint.Supervisor

  @endpoint Endpoint
  @static Path.expand("../../priv/static", __DIR__)
  @icons ["favicon.ico", "icon.svg", "apple-touch-icon.png"]
  @pages ["/", "/progress", "/controls", "/landing"]

  # The Progress and Controls pages read the database through the StateKeeper.
  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  # Scenario: A page links digested icon files

  defgiven ~r/^the app runs with digested static files, as in prod\z/, _, _ do
    out = Path.join(System.tmp_dir!(), "conductor-377-#{System.unique_integer([:positive])}")
    Mix.Task.rerun("phx.digest", [@static, "-o", out, "--no-compile"])
    manifest = out |> Path.join("cache_manifest.json") |> File.read!() |> Jason.decode!()

    copies =
      for icon <- @icons do
        digested = Map.fetch!(manifest["latest"], icon)
        File.cp!(Path.join(out, digested), Path.join(@static, digested))
        Path.join(@static, digested)
      end

    # Phoenix reads the manifest under the app's own folder, so it goes to the test build, not to the repo.
    inner = "tmp/conductor_377/cache_manifest.json"
    File.mkdir_p!(Path.dirname(Application.app_dir(:conductor, inner)))
    File.cp!(Path.join(out, "cache_manifest.json"), Application.app_dir(:conductor, inner))
    Config.put(Endpoint, :cache_static_manifest, inner)
    Supervisor.warmup(Endpoint)

    on_exit(fn ->
      Config.put(Endpoint, :cache_static_manifest, nil)
      Config.put(Endpoint, :cache_static_manifest_latest, nil)
      Config.clear_cache(Endpoint)
      Enum.each(copies, &File.rm!/1)
      File.rm_rf!(out)
      File.rm_rf!(Application.app_dir(:conductor, "tmp/conductor_377"))
    end)

    :ok
  end

  defwhen ~r/^the Owner opens a page\z/, _, _ do
    hrefs =
      for path <- @pages, href <- icon_hrefs(path), uniq: true do
        href
      end

    {:ok, %{hrefs: hrefs}}
  end

  defthen ~r/^each icon link of the page loads its icon file with 200\z/, _, %{hrefs: hrefs} do
    # Each icon links its digested name, as in prod: else the test proves nothing about the live app.
    assert length(hrefs) == length(@icons), "the pages link other icons: #{inspect(hrefs)}"
    assert Enum.all?(hrefs, &(&1 =~ ~r/-[0-9a-f]{32}\.\w+\?vsn=d\z/)), inspect(hrefs)

    for href <- hrefs do
      response = get(build_conn(), href)
      assert response.status == 200, "#{href} answers #{response.status}"
      assert ["image/" <> _] = Plug.Conn.get_resp_header(response, "content-type")
    end

    :ok
  end

  defp icon_hrefs(path) do
    page = get(build_conn(), path)
    assert page.status == 200, "#{path} answers #{page.status}"

    page.resp_body
    |> LazyHTML.from_document()
    |> LazyHTML.query("link[rel=icon], link[rel=apple-touch-icon]")
    |> LazyHTML.attribute("href")
  end
end
