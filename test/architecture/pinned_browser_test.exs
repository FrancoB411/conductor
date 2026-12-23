defmodule Conductor.Architecture.PinnedBrowserTest do
  @moduledoc """
  The visual test draws the same pixels on the workstation and in CI because both run Playwright with the Chromium and
  the fonts of `flake.nix` (conductor#406, docs/decisions/20261210000937-visual-baselines-from-the-nix-pinned-browser.md). This test checks each pin:

  - `test/visual/package.json` pins `@playwright/test` and `playwright` at the `playwright-driver` of nixpkgs: the npm
    package and the browser must be the same release.
  - The devShell gives Node, the browser and the fonts, and one `fonts.conf` that lists only those fonts.
  - `test/visual/playwright.config.mjs` draws one way on each host.
  - The jobs e2e-1, e2e-2 and suite of `.gitea/workflows/pr-qa.yml` run the browser of the devShell and write no picture
    into their log; each part keeps the pictures of a failed visual test as an artifact (conductor#416).
  - The jobs e2e-1 and e2e-2 download tailwind and esbuild in a step of their own, in up to 3 tries (conductor#705).

  It runs `nix eval` on the flake, and node on the config, which needs `npm ci` in `test/visual`.
  """
  use ExUnit.Case, async: true

  @shell ".#devShells.x86_64-linux.default"
  @visual "test/visual"
  @workflow ".gitea/workflows/pr-qa.yml"

  test "package.json pins Playwright at the playwright-driver of nixpkgs" do
    driver = nix_eval!(["--raw", "#{@shell}.playwrightVersion"])
    package = @visual |> Path.join("package.json") |> File.read!() |> JSON.decode!()
    lock = @visual |> Path.join("package-lock.json") |> File.read!() |> JSON.decode!()

    for name <- ["@playwright/test", "playwright"] do
      assert package["devDependencies"][name] == driver,
             "test/visual/package.json pins #{name} at #{package["devDependencies"][name]}, " <>
               "but nixpkgs has playwright-driver #{driver}"

      assert lock["packages"]["node_modules/#{name}"]["version"] == driver,
             "test/visual/package-lock.json holds #{name} #{lock["packages"]["node_modules/#{name}"]["version"]}"
    end
  end

  test "the devShell gives Node, the pinned browser and only its own fonts" do
    shell =
      nix_eval!([
        "--json",
        @shell,
        "--apply",
        """
        d: {
          names = map (p: p.pname or p.name) d.nativeBuildInputs;
          paths = map (p: p.outPath) d.nativeBuildInputs;
          browsers = d.PLAYWRIGHT_BROWSERS_PATH;
          skip = d.PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS;
          fonts = d.FONTCONFIG_FILE;
        }
        """
      ])
      |> JSON.decode!()

    for name <- ["nodejs", "dejavu-fonts", "liberation-fonts", "noto-fonts-color-emoji"],
        do:
          assert(name in shell["names"], "the devShell lacks #{name}: #{inspect(shell["names"])}")

    assert shell["browsers"] =~ ~r{^/nix/store/[a-z0-9]+-playwright-browsers\z}
    assert shell["skip"] == "true"
    assert shell["fonts"] =~ ~r{^/nix/store/[a-z0-9]+-fonts\.conf\z}

    # The fonts.conf is built with the devShell; its font folders are those of the font packages of the devShell only.
    assert File.exists?(shell["fonts"]), "#{shell["fonts"]} is not built: run `nix develop` once"
    dirs = Regex.scan(~r{<dir>([^<]+)</dir>}, File.read!(shell["fonts"]), capture: :all_but_first)

    font_paths =
      shell["paths"]
      |> Enum.zip(shell["names"])
      |> Enum.filter(fn {_, name} -> name =~ "fonts" end)

    assert dirs != []

    for [dir] <- dirs, String.starts_with?(dir, "/nix/store/") do
      assert Enum.any?(font_paths, fn {path, _} -> String.starts_with?(dir, path) end),
             "fonts.conf lists #{dir}, which is no font of the devShell"
    end

    refute Enum.any?(dirs, fn [dir] -> not String.starts_with?(dir, "/nix/store/") end),
           "fonts.conf lists a folder of the host: #{inspect(dirs)}"

    # Its rules come from the store only, and never read the rules of the user or of the host.
    includes =
      Regex.scan(~r{<include[^>]*>([^<]+)</include>}, File.read!(shell["fonts"]),
        capture: :all_but_first
      )

    assert includes != []

    for [include] <- includes do
      assert include =~ ~r{^/nix/store/[^/]+-fontconfig-[^/]+/etc/fonts/conf\.d/[^/]+\.conf\z},
             include

      refute include =~ ~r{/5[01]-(user|local)\.conf\z}, include
    end
  end

  test "the Playwright config draws one way on each host" do
    {out, 0} =
      System.cmd(
        "node",
        [
          "--input-type=module",
          "-e",
          ~S|const c = (await import("./playwright.config.mjs")).default; console.log(JSON.stringify({use: c.use, expect: c.expect}))|
        ],
        cd: @visual
      )

    config = out |> String.split("\n", trim: true) |> List.last() |> JSON.decode!()
    assert config["use"]["deviceScaleFactor"] == 1
    args = config["use"]["launchOptions"]["args"]
    assert "--font-render-hinting=none" in args
    assert "--disable-gpu" in args

    refute Map.has_key?(config["use"]["launchOptions"], "executablePath"),
           "the devShell picks the browser"

    assert config["expect"]["toHaveScreenshot"]["maxDiffPixels"] == 0
  end

  test "the jobs e2e-1, e2e-2 and suite run the browser of the devShell, and write no picture into their log" do
    workflow = YamlElixir.read_from_file!(@workflow)

    for job <- ["e2e-1", "e2e-2", "suite"] do
      steps = get_in(workflow, ["jobs", job, "steps"])
      runs = Enum.map_join(steps, "\n", &(&1["run"] || ""))

      assert Enum.any?(
               steps,
               &(&1["name"] == "Install Nix" and &1["run"] =~ "install.determinate.systems")
             ),
             "the job #{job} installs Nix"

      assert Enum.any?(
               steps,
               &(&1["uses"] == "actions/cache@v3" and &1["with"]["path"] == "~/nix-cache")
             ),
             "the job #{job} caches the Nix store"

      assert runs =~ ~s(echo "PLAYWRIGHT_BROWSERS_PATH=),
             "the steps of the job #{job} get the browser of the devShell"

      assert runs =~ ~s(echo "FONTCONFIG_FILE=),
             "the steps of the job #{job} get the fonts of the devShell"

      refute runs =~ "playwright install", "Playwright downloads no browser of its own"
    end

    for {job, %{"steps" => steps}} <- workflow["jobs"], step <- steps do
      refute (step["run"] || "") =~ "base64",
             "#{@workflow}: the job #{job} writes base64 into its log"

      refute inspect(step["with"]) =~ "ms-playwright",
             "#{@workflow}: the job #{job} caches Playwright's own browser"
    end

    for job <- ["e2e-1", "e2e-2"] do
      assert Enum.any?(get_in(workflow, ["jobs", job, "steps"]), fn step ->
               step["uses"] == "actions/upload-artifact@v3" and step["if"] =~ "failure()" and
                 step["with"]["path"] == "test/visual/out/pictures/"
             end),
             "the job #{job} keeps the pictures of a failed visual test as an artifact"
    end
  end

  test "the jobs e2e-1 and e2e-2 get tailwind and esbuild before the browser tests, in up to 3 tries" do
    workflow = YamlElixir.read_from_file!(@workflow)

    # One 504 of GitHub inside a test failed both jobs (conductor#705).
    setup =
      "mix assets.setup || { sleep 15; mix assets.setup; } || { sleep 30; mix assets.setup; }"

    for job <- ["e2e-1", "e2e-2"] do
      runs = workflow |> get_in(["jobs", job, "steps"]) |> Enum.map(&(&1["run"] || ""))
      download = Enum.find_index(runs, &(&1 == setup))
      browser = Enum.find_index(runs, &(&1 =~ "mix test.e2e"))
      assert download, "the job #{job} has no step that runs `#{setup}`"
      assert download < browser, "the job #{job} downloads the programs after its browser tests"
    end
  end

  defp nix_eval!(args) do
    {out, code} =
      System.cmd("nix", ["--extra-experimental-features", "nix-command flakes", "eval" | args])

    assert code == 0, out
    out
  end
end
