defmodule Conductor.Features.Conductor589Test do
  # dendral/conductor#589: each CI job of PR QA and Code Scan runs in one image, the stage ci of the Dockerfile, and
  # installs no package at its start. The scenarios run the real step build of the image job with a stand-in docker,
  # read the job graph of both workflows, and run the real step of the gate job test with stand-in results.
  # The pull request of conductor#589 gives the CI runs that show the runner's Docker does the same.
  # This file holds no dollar sign: Gitea's fill changes each one in test/**. @d is the dollar sign.
  use Cabbage.Feature, async: true, file: "conductor-589.feature"

  alias Conductor.PrQa

  @moduletag :tmp_dir

  @d "\x24"

  @workflows [".gitea/workflows/pr-qa.yml", ".gitea/workflows/code-scan.yml"]
  @tag_of_image "#{@d}{{ needs.image.outputs.tag }}"
  @first_step "The image job gave this job its image"

  # Scenario: A push with an unchanged Dockerfile

  defgiven ~r/^the runner's Docker holds the CI image of the current Dockerfile\z/, _, %{
    tmp_dir: tmp
  } do
    {:ok, %{bin: docker(tmp, inspect: 0, build: 0), repo: File.cwd!()}}
  end

  defwhen ~r/^the Engineer pushes a commit to a pull request\z/, _, state do
    {:ok, %{results: build_in_each_workflow(state)}}
  end

  defthen ~r/^the image job builds nothing, and no job runs apt-get\z/, _, %{results: results} do
    for {path, {out, code}, log, outputs} <- results do
      assert code == 0, "#{path}: the image job fails:\n#{out}"

      refute log =~ "docker build",
             "#{path}: the image job builds an image that the runner holds:\n#{log}"

      assert outputs == %{"tag" => tag(File.read!("Dockerfile"))}
    end

    for path <- @workflows, {name, job} <- jobs(path), step <- job["steps"] do
      refute (step["run"] || "") =~ "apt-get", "#{path}: the job #{name} runs apt-get"
    end

    assert_jobs_run_the_image()
  end

  # Scenario: A pull request changes the Dockerfile

  defgiven ~r/^a pull request that changes the Elixir version in the Dockerfile\z/, _, %{
    tmp_dir: tmp
  } do
    repo = Path.join(tmp, "repo")
    File.mkdir_p!(repo)

    dockerfile =
      String.replace(
        File.read!("Dockerfile"),
        ~r/^ARG ELIXIR_VERSION=.*/m,
        "ARG ELIXIR_VERSION=9.9.9"
      )

    refute dockerfile == File.read!("Dockerfile")
    File.write!(Path.join(repo, "Dockerfile"), dockerfile)
    {:ok, %{bin: docker(tmp, inspect: 1, build: 0), repo: repo, dockerfile: dockerfile}}
  end

  defwhen ~r/^CI runs on it\z/, _, state do
    {:ok, %{results: build_in_each_workflow(state)}}
  end

  defthen ~r/^the image job builds a new image, and each job runs the new Elixir\z/,
          _,
          %{results: results, dockerfile: dockerfile} do
    new = tag(dockerfile)
    refute new == tag(File.read!("Dockerfile"))

    for {path, {out, code}, log, outputs} <- results do
      assert code == 0, "#{path}: the image job fails:\n#{out}"

      assert log =~ "docker build --target ci -t #{new} ",
             "#{path}: the image job builds no new image:\n#{log}"

      assert log =~ "docker image prune -af --filter label=conductor.ci=1 --filter until=168h"
      assert outputs == %{"tag" => new}
    end

    # The stage ci stands on the image of ELIXIR_VERSION, as the release does.
    assert from_image(dockerfile, "ci") == "#{@d}{BUILDER_IMAGE}"
    assert from_image(dockerfile, "builder") == "#{@d}{BUILDER_IMAGE}"
    assert dockerfile =~ ~r/^ARG BUILDER_IMAGE=.*\x24\{ELIXIR_VERSION\}/m
    assert_jobs_run_the_image()
  end

  # Scenario: The image build fails

  defgiven ~r/^a Dockerfile whose ci stage does not build\z/, _, %{tmp_dir: tmp} do
    {:ok, %{bin: docker(tmp, inspect: 1, build: 1), repo: File.cwd!()}}
  end

  defwhen ~r/^CI runs\z/, _, state do
    {:ok, %{results: build_in_each_workflow(state)}}
  end

  defthen ~r/^the gate job test fails and names each job that did not pass\z/, _, %{
    results: results
  } do
    for {path, {out, code}, _log, outputs} <- results do
      assert code != 0, "#{path}: the image job passes when docker build fails"
      assert out =~ "docker build of conductor-ci:", out

      assert outputs == %{},
             "#{path}: the image job gives a tag of an image that it did not build"
    end

    # Each job that needs the image runs, and its first step fails: a required check is never a skip.
    for path <- @workflows, {name, job} <- jobs(path), needs_image?(job) do
      [first | _steps] = job["steps"]

      assert first["name"] == @first_step,
             "#{path}: the job #{name} does not check its image first"

      {out, code} = PrQa.sh(String.replace(first["run"], @tag_of_image, ""))
      assert code != 0, "#{path}: the job #{name} passes with no image"
      assert out =~ "the image job failed", out
    end

    gate = jobs(".gitea/workflows/pr-qa.yml")["test"]
    assert "image" in gate["needs"], "the gate job test does not wait on the image job"
    [step] = gate["steps"]

    failed =
      for {name, job} <- jobs(".gitea/workflows/pr-qa.yml"),
          name == "image" or needs_image?(job),
          into: %{} do
        {name, "failure"}
      end

    {out, code} = PrQa.gate(step["run"], failed)
    assert code != 0, out

    for name <- Map.keys(failed),
        name in gate["needs"],
        do: assert(out =~ "#{name} (failure)", out)
  end

  test "both workflows build the image with the same image job" do
    [pr_qa, code_scan] = Enum.map(@workflows, &jobs(&1)["image"])
    assert pr_qa == code_scan
    assert pr_qa["container"]["image"] =~ ~r/^docker:\d+-cli\z/
  end

  test "the stage ci copies no file, so the Dockerfile alone gives its tag" do
    stage = stage(File.read!("Dockerfile"), "ci")
    refute stage =~ ~r/^\s*(COPY|ADD)\b/m
    assert stage =~ ~r/^LABEL conductor\.ci=1\n/m
  end

  # The jobs that run Elixir run in the image of the image job, after it, and also when it fails.
  defp assert_jobs_run_the_image do
    for path <- @workflows, {name, job} <- jobs(path), job["container"], name != "image" do
      refute job["container"]["image"] =~ "hexpm/elixir",
             "#{path}: the job #{name} names an Elixir image"

      assert job["container"]["image"] == @tag_of_image,
             "#{path}: the job #{name} does not run in the CI image"

      assert needs_image?(job), "#{path}: the job #{name} does not wait on the image job"

      assert job["if"] == "#{@d}{{ !cancelled() }}",
             "#{path}: the job #{name} skips when the image job fails"
    end
  end

  # A job that starts in the image of the image job; the gate job test needs it too, but runs in no container.
  defp needs_image?(job), do: job["container"] != nil and "image" in List.wrap(job["needs"])

  # Runs the step build of the image job of each workflow in `repo`, with the docker of `bin`. Returns the workflow,
  # the step's output and exit code, the log of docker and the outputs of the step.
  defp build_in_each_workflow(%{bin: bin, repo: repo, tmp_dir: tmp}) do
    for path <- @workflows do
      log = Path.join(tmp, "log")
      output = Path.join(tmp, "github_output")
      File.write!(log, "")
      File.write!(output, "")
      step = Enum.find(jobs(path)["image"]["steps"], &(&1["id"] == "build"))
      assert step, "#{path}: the image job has no step build"

      result =
        PrQa.sh(step["run"],
          cd: repo,
          env: [
            {"PATH", bin <> ":" <> System.get_env("PATH")},
            {"GITHUB_OUTPUT", output},
            {"LOG", log}
          ]
        )

      {path, result, File.read!(log), PrQa.read_outputs(output)}
    end
  end

  # A stand-in docker: it logs each call, `image inspect` exits `inspect` and `build` exits `build`.
  defp docker(tmp, inspect: inspect, build: build) do
    bin = Path.join(tmp, "bin")
    File.mkdir_p!(bin)

    File.write!(Path.join(bin, "docker"), """
    #!/bin/sh
    echo "docker #{@d}*" >> "#{@d}LOG"
    case "#{@d}1 #{@d}2" in
      "image inspect") exit #{inspect} ;;
      build*) exit #{build} ;;
    esac
    """)

    File.chmod!(Path.join(bin, "docker"), 0o755)
    bin
  end

  defp tag(dockerfile) do
    "conductor-ci:" <>
      binary_part(Base.encode16(:crypto.hash(:sha256, dockerfile), case: :lower), 0, 16)
  end

  # The image that the stage `name` stands on, through the stages it builds on.
  defp from_image(dockerfile, name) do
    froms =
      Map.new(Regex.scan(~r/^FROM\s+(\S+)\s+AS\s+(\S+)/mi, dockerfile), fn [_, from, as] ->
        {as, from}
      end)

    from = Map.fetch!(froms, name)
    if Map.has_key?(froms, from), do: from_image(dockerfile, from), else: from
  end

  # The lines of the stage `name`, up to the next FROM.
  defp stage(dockerfile, name) do
    [_before, rest] = Regex.split(~r/^FROM\s+\S+\s+AS\s+#{name}\s*\n/mi, dockerfile, parts: 2)
    rest |> String.split(~r/^FROM\s/m, parts: 2) |> hd()
  end

  defp jobs(path), do: path |> YamlElixir.read_from_file!() |> Map.fetch!("jobs")
end
