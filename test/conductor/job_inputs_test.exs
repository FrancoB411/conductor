Code.require_file("scripts/job_inputs.exs")

defmodule Conductor.JobInputsTest do
  # conductor#776: "A job is skipped only for inputs that passed." The first tests hash trees with scripts/job_inputs.exs.
  # The later ones run the real steps of the skippable jobs of pr-qa.yml, to see which run leaves a record.
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Conductor.SameInputs

  alias Conductor.JobInputs
  alias Conductor.PrQa

  @moduletag :tmp_dir

  @image "conductor-ci:1"

  # A tree as git ls-tree prints it: one line for each path, with the hash of its content.
  defp tree(files) do
    for {path, content} <- Enum.sort(files),
        do: "100644 blob #{Base.encode16(:crypto.hash(:sha, content))}\t#{path}"
  end

  defp key(files, inputs \\ ""), do: JobInputs.key_of(tree(files), "laws", @image, inputs)

  defp code_path do
    gen all(
          folder <- member_of(["lib/", "test/", "config/", "priv/prompts/", ".gitea/workflows/"]),
          name <- string(:alphanumeric, min_length: 1),
          type <- member_of([".ex", ".yml", " x.lock"])
        ) do
      folder <> name <> type
    end
  end

  defp text_path do
    gen all(
          name <- string(:alphanumeric, min_length: 1),
          path <-
            member_of(["guides/#{name}.svg", "docs/#{name}", "#{name}.md", "test/#{name}.md"])
        ) do
      path
    end
  end

  defp code_files, do: map_of(code_path(), binary(), min_length: 1)

  property "two trees that differ in one input file have different keys" do
    check all(
            files <- code_files(),
            path <- member_of(Map.keys(files)),
            content <- binary(),
            content != files[path],
            new <- code_path(),
            not is_map_key(files, new)
          ) do
      key = key(files)
      assert key(Map.put(files, path, content)) != key
      assert key(Map.put(files, new, files[path])) != key
      # A file that moves is another input.
      assert key(files |> Map.delete(path) |> Map.put(new, files[path])) != key
    end
  end

  property "two trees that differ only in text that the job does not read have the same key" do
    check all(files <- code_files(), text <- map_of(text_path(), binary())) do
      assert key(Map.merge(files, text)) == key(files)
    end
  end

  test "a prompt is an input, also as Markdown" do
    files = %{"lib/a.ex" => "1", "priv/prompts/engineer/first.md" => "1"}
    assert key(files) != key(%{files | "priv/prompts/engineer/first.md" => "2"})
  end

  test "with a list, only its files and folders are inputs" do
    files = %{
      "lib/core/a.ex" => "1",
      "lib/core.ex" => "1",
      "mix.lock" => "1",
      "mix.lock.old" => "1"
    }

    inputs = "lib/core/ mix.lock"
    key = key(files, inputs)

    for path <- ["lib/core/a.ex", "mix.lock"],
        do: assert(key(%{files | path => "2"}, inputs) != key, path)

    for path <- ["lib/core.ex", "mix.lock.old"],
        do: assert(key(%{files | path => "2"}, inputs) == key, path)
  end

  test "another job and another image have another key, and a list that names no file raises" do
    tree = tree(%{"lib/a.ex" => "1"})

    keys =
      for job <- ["e2e-1", "e2e-2"],
          image <- [@image, "conductor-ci:2"],
          do: JobInputs.key_of(tree, job, image)

    assert Enum.uniq(keys) == keys
    assert_raise RuntimeError, ~r/no file/, fn -> JobInputs.key_of(tree, "laws", @image, "x/") end
  end

  test "the text files are those of the step Code changed? of each skippable job" do
    paths =
      ~w(a.md lib/a.md a.mdx guides/a.svg lib/guides/a docs/a LICENSE LICENSE.txt lib/LICENSE lib/a.ex)

    for job <- jobs() do
      step = PrQa.step!(job, "Code changed?")
      [_grep, pattern] = Regex.run(~r/grep -qvE '([^']+)'/, step)
      text = Regex.compile!(pattern)

      for path <- paths do
        same? = key(%{"mix.exs" => "1", path => "1"}) == key(%{"mix.exs" => "1", path => "2"})
        assert same? == (path =~ text), "#{job}: #{path}"
      end
    end
  end

  test "a job with no name or no image gets no key", %{tmp_dir: tmp} do
    output = Path.join(tmp, "github_output")
    env = [{"GITHUB_JOB", "laws"}, {"IMAGE", @image}, {"GITHUB_OUTPUT", output}, {"INPUTS", nil}]
    args = ["-r", "scripts/job_inputs.exs", "-e", "Conductor.JobInputs.main()"]

    for name <- ["GITHUB_JOB", "IMAGE"], missing <- [nil, ""] do
      env = List.keyreplace(env, name, 0, {name, missing})
      {out, code} = System.cmd("elixir", args, env: env, stderr_to_stdout: true)
      assert code != 0
      assert out =~ "the environment variable #{name} is not set"
      refute File.exists?(output)
    end

    assert {_out, 0} = System.cmd("elixir", args, env: env, stderr_to_stdout: true)
    assert File.read!(output) =~ ~r/\Akey=passed-laws-[0-9a-f]{64}\n\z/
  end

  test "each file of the list of law-mutants, and each tool version, changes its key", %{
    tmp_dir: tmp
  } do
    pull = pull_request!(tmp)
    mutants = Enum.find(PrQa.steps!("law-mutants"), &(&1["id"] == "mutants"))

    tools =
      ~w(.gitea/workflows/pr-qa.yml scripts/job_inputs.exs mix.lock flake.nix flake.lock lean-toolchain)

    assert run(pull, "law-mutants", 0).passed?

    for {input, n} <- Enum.with_index(String.split(mutants["env"]["INPUTS"]) ++ tools, 1) do
      push!(pull, if(String.ends_with?(input, "/"), do: input <> "a.ex", else: input))
      result = run(pull, "law-mutants", n)
      assert tests("law-mutants") in result.ran, "a change of #{input} skips the broken copies"
    end

    push!(pull, "lib/conductor_web/router.ex")
    refute tests("law-mutants") in run(pull, "law-mutants", 99).ran
  end

  test "a red job and a cancelled job leave no record, and a green one leaves one", %{
    tmp_dir: tmp
  } do
    pull = pull_request!(tmp)

    for job <- jobs() do
      # The record comes last: no step after it can turn the job red.
      assert List.last(PrQa.steps!(job))["uses"] == "actions/cache/save@v4.1.2"
      # A step that may fail with no red job would leave a record.
      refute Enum.any?(PrQa.steps!(job), & &1["continue-on-error"])

      refute run(pull, job, 1, red: tests(job)).passed?
      refute run(pull, job, 2, cancel: tests(job)).passed?
      assert records(pull) == [], "the job #{job} leaves a record"

      assert run(pull, job, 3).passed?
      assert [record] = records(pull)
      assert record =~ ~r/\Apassed-#{job}-[0-9a-f]{64}\z/
      File.rm_rf!(Path.join(pull.cache, record))
    end
  end
end
