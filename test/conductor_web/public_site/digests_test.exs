defmodule ConductorWeb.PublicSite.DigestsTest do
  # Not async: `render/2` changes the config of the endpoint, which every test shares.
  use ExUnit.Case, async: false

  alias ConductorWeb.Endpoint
  alias ConductorWeb.PublicSite.Digests

  @moduletag :tmp_dir
  @plain "/assets/css/app.css"

  setup %{tmp_dir: folder} do
    manifest = Path.join(folder, "cache_manifest.json")

    File.write!(
      manifest,
      ~s({"digests": {}, "latest": {"assets/css/app.css": "assets/css/app-abc.css"}})
    )

    File.write!(Path.join(folder, "app.css.gz"), "")
    Digests.start_endpoint()
  end

  test "render/2 gives the digested address, then the plain one again", %{tmp_dir: folder} do
    assert Digests.render(folder, fn -> Endpoint.static_path(@plain) end) =~ "app-abc.css"
    assert Endpoint.static_path(@plain) == @plain
    assert File.ls!(folder) == []
  end

  test "a render that raises leaves no digested address and no file", %{tmp_dir: folder} do
    assert_raise RuntimeError, "no page", fn ->
      Digests.render(folder, fn -> raise "no page" end)
    end

    assert Endpoint.static_path(@plain) == @plain
    assert File.ls!(folder) == []
  end
end
