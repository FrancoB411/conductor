defmodule Conductor.Features.Conductor406Test do
  # dendral/conductor#406: the visual test makes the same pictures on the workstation and in CI, because both run
  # Playwright with the Chromium and the fonts of flake.nix. The scenarios run the real visual test of the Storybook
  # (test/visual/stories.spec.mjs) on the story page of the icon, at 1440 px, with the baselines in a temporary folder
  # (BASELINES), so they never touch test/visual/baselines/. Scenario 3 reads the artifact step of the job e2e of
  # .gitea/workflows/pr-qa.yml, and checks that the folder it uploads holds the pictures of the failed run.
  # Tagged e2e: it needs the shell of flake.nix and `npm ci` in test/visual, as the end-to-end step of CI gives it.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-406.feature"

  @moduletag :tmp_dir
  @moduletag :e2e
  # `timeout: ...`: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  @visual Path.expand("../visual", __DIR__)
  @workflow ".gitea/workflows/pr-qa.yml"
  # The baseline of the story page of the icon at 1440 px, and of the paragraph, a different picture.
  @icon "story-icon-1440.png"
  @lead "story-lead-1440.png"

  setup_all do
    # The story pages load the app's stylesheet, which `mix tailwind conductor` builds into priv/static.
    Mix.Task.rerun("tailwind", ["conductor"])
    %{pages: pages} = Conductor.StoryPages.save()
    assert Enum.any?(pages, &(&1.story == "icon")), "the Storybook has the story page of the icon"
    :ok
  end

  # Scenario: The Engineer makes a baseline locally

  defgiven ~r/^a story page with no baseline\z/, _, %{tmp_dir: tmp} do
    baselines = Path.join(tmp, "baselines")
    File.mkdir_p!(baselines)
    refute File.exists?(Path.join(baselines, @icon))
    {:ok, %{baselines: baselines}}
  end

  # The update command of the Engineer (`make baselines`) sets UPDATE_BASELINES=1 in the shell of flake.nix.
  defwhen ~r/^the Engineer runs the update command in the Nix shell\z/,
          _,
          %{baselines: baselines} = state do
    assert nix_shell?(), "the test runs in the shell of flake.nix: `nix develop`"
    {out, code} = visual(state, baselines, [{"UPDATE_BASELINES", "1"}])
    assert code == 0, out
    {:ok, %{}}
  end

  defthen ~r/^the new baseline is written on the Engineer's machine\z/, _, %{baselines: baselines} do
    assert File.exists?(Path.join(baselines, @icon))
  end

  defthen ~r/^CI passes on that baseline with no pixel changed\z/,
          _,
          %{baselines: baselines} = state do
    picture = File.read!(Path.join(baselines, @icon))
    {out, code} = visual(state, baselines, [])
    assert code == 0, out
    assert out =~ "1 passed", out
    assert File.read!(Path.join(baselines, @icon)) == picture, "the run wrote no new baseline"
  end

  # Scenario: A changed page fails CI with one line

  defgiven ~r/^a page whose picture differs from its baseline\z/, _, %{tmp_dir: tmp} do
    {:ok, %{baselines: differing(tmp)}}
  end

  defwhen ~r/^CI runs the visual tests\z/, _, %{baselines: baselines} = state do
    {out, code} = visual(state, baselines, [])
    {:ok, %{out: out, code: code}}
  end

  defthen ~r/^CI fails, and its log names the baseline file and the pixels that differ, and holds no picture\z/,
          _,
          %{out: out, code: code} do
    assert code != 0, out
    lines = String.split(out, "\n")
    assert [line] = Enum.filter(lines, &(&1 =~ @icon)), out
    assert line =~ ~r/#{Regex.escape(@icon)}: \d+ pixels differ/, out

    # A PNG in base64 starts with iVBORw0KGgo; no line of the log comes near the 64 KiB cut of the runner.
    refute out =~ "iVBORw0KGgo"
    assert Enum.all?(lines, &(byte_size(&1) < 1000)), out
  end

  # Scenario: CI keeps the pictures as an artifact

  # The icon's baseline differs from the page, and the 390 px baseline is missing, so the run makes a new picture.
  defgiven ~r/^a CI run whose visual test failed\z/, _, %{tmp_dir: tmp} = state do
    baselines = differing(tmp)
    {out, code} = visual(state, baselines, [], ["--project=1440", "--project=390"])
    assert code != 0, out
    assert out =~ "story-icon-390.png: no baseline; the run wrote it", out
    {:ok, %{}}
  end

  defwhen ~r/^the run ends\z/, _, _ do
    step = artifact_step!()
    {:ok, %{step: step}}
  end

  defthen ~r/^the run holds an artifact with each new and each differing picture, and its diff\z/,
          _,
          %{step: step, tmp_dir: tmp} do
    # The step uploads the folder that the reporter fills when no PICTURES is set; the scenario set it to its own.
    {default, 0} =
      System.cmd(
        "node",
        ["--input-type=module", "-e", ~S{console.log((await import("./reporter.mjs")).pictures)}],
        cd: @visual,
        env: [{"PICTURES", ""}]
      )

    assert Path.expand(step["with"]["path"]) == String.trim(default)

    kept = tmp |> Path.join("pictures") |> File.ls!() |> Enum.sort()
    # The differing picture: the new picture, its baseline and their diff.
    assert "story-icon-actual-1440.png" in kept, inspect(kept)
    assert "story-icon-1440.png" in kept, inspect(kept)
    assert "story-icon-diff-1440.png" in kept, inspect(kept)
    # The new picture, which had no baseline.
    assert "story-icon-actual-390.png" in kept, inspect(kept)
  end

  # The baselines of a failed run: the icon's baseline is the picture of another page.
  defp differing(tmp) do
    baselines = Path.join(tmp, "baselines")
    File.mkdir_p!(baselines)
    File.cp!(Path.join([@visual, "baselines", @lead]), Path.join(baselines, @icon))
    baselines
  end

  # The visual test of the Storybook on the story page of the icon, with the baselines of `baselines`; the pictures of
  # a failed test go to the folder pictures of the scenario.
  defp visual(%{tmp_dir: tmp}, baselines, env, projects \\ ["--project=1440"]) do
    System.cmd(
      "npx",
      ["playwright", "test", "stories.spec.mjs", "--grep", " icon"] ++ projects,
      cd: @visual,
      # UPDATE_BASELINES is empty unless the step sets it, also under `make baselines`, which sets it for each test.
      env:
        Map.merge(
          %{
            "BASELINES" => baselines,
            "PICTURES" => Path.join(tmp, "pictures"),
            "UPDATE_BASELINES" => ""
          },
          Map.new(env)
        ),
      stderr_to_stdout: true
    )
  end

  defp nix_shell? do
    Enum.all?(
      ["PLAYWRIGHT_BROWSERS_PATH", "FONTCONFIG_FILE"],
      &String.starts_with?(System.get_env(&1, ""), "/nix/store/")
    )
  end

  # The step of the job e2e-1 that uploads the pictures of a failed visual test, in an artifact named by its part, so
  # the pictures of one part never replace those of the other. The job e2e-2 runs the same steps (conductor#438).
  defp artifact_step! do
    steps = @workflow |> YamlElixir.read_from_file!() |> get_in(["jobs", "e2e-1", "steps"])

    step =
      Enum.find(steps, fn step ->
        step["uses"] == "actions/upload-artifact@v3" and step["if"] =~ "failure()" and
          step["with"]["name"] =~ ~r/^visual-pictures-.\{\{ env\.PART \}\}\z/
      end)

    assert step, "#{@workflow}: the job e2e-1 uploads the pictures of a failed visual test"
    step
  end
end
