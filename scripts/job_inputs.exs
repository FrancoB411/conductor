defmodule Conductor.JobInputs do
  @moduledoc """
  The key of the inputs of a CI job (conductor#776). A job of `.gitea/workflows/pr-qa.yml` that passed keeps a record
  with this key in the CI cache. A later run of the job that finds the record of its own key skips its work, because
  exactly these inputs passed. The test of this file keeps the rule: test/conductor/job_inputs_test.exs.

  The key holds a hash of the name of the job, the CI image, and the path, the mode and the content of each input in
  the commit HEAD. The versions of the tools are in the image and in the files, such as `flake.lock` and `mix.lock`.
  With no list, the inputs are all files of the commit but the text files that the step "Code changed?" names. A file
  of `priv/prompts/` is an input also when it is Markdown: the app reads it.

  Each job runs it with the plain Elixir of the image, with no deps:

      elixir -r scripts/job_inputs.exs -e 'Conductor.JobInputs.main()'

  It reads `GITHUB_JOB` and `IMAGE`. `INPUTS` may hold a shorter list, with a space between two paths: a folder ends in
  "/". It writes `key=<key>` to the file `GITHUB_OUTPUT`.

  **Bound:** one record of about 320 bytes for each job and key, in the CI cache: at most 4 records for each run of
  PR QA, so 1,000 runs leave at most 1.3 MB. **Remover:** the cache server of the CI runner deletes a record 7 days
  after its last use, and at most 30 days after the job wrote it.
  """

  # The text files of the step "Code changed?" of pr-qa.yml.
  @text ~r/(\.md\z|\Aguides\/|\Adocs\/|\ALICENSE\z)/

  def main do
    key = key(File.cwd!(), env!("GITHUB_JOB"), env!("IMAGE"), System.get_env("INPUTS", ""))
    File.write!(env!("GITHUB_OUTPUT"), "key=#{key}\n", [:append])
    IO.puts("The key of the inputs of this job: #{key}")
  end

  @doc "The key of the job `job` in the image `image`, for the commit HEAD of the git work tree `dir`."
  def key(dir, job, image, inputs \\ "") do
    {tree, 0} = System.cmd("git", ["ls-tree", "-r", "-z", "HEAD"], cd: dir)
    key_of(String.split(tree, <<0>>, trim: true), job, image, inputs)
  end

  @doc "The key for the lines `tree` of `git ls-tree`: the mode, the type and the hash of a file, a tab and its path."
  def key_of(tree, job, image, inputs \\ "") do
    list = String.split(inputs)
    files = Enum.filter(tree, &input?(path(&1), list))
    if files == [], do: raise("no file of the commit is an input of the job #{job}: #{inputs}")

    # Each part ends with a zero byte, which no path holds, so two lists of parts never give one text.
    text = Enum.map([job, image | files], &[&1, 0])
    hash = :crypto.hash(:sha256, text) |> Base.encode16(case: :lower)
    "passed-#{job}-#{hash}"
  end

  defp path(line), do: line |> String.split("\t", parts: 2) |> List.last()

  defp input?("priv/prompts/" <> _file, []), do: true
  defp input?(path, []), do: not (path =~ @text)
  defp input?(path, list), do: Enum.any?(list, &in?(path, &1))

  defp in?(path, input),
    do:
      if(String.ends_with?(input, "/"), do: String.starts_with?(path, input), else: path == input)

  defp env!(name) do
    case System.get_env(name, "") do
      "" -> raise "the environment variable #{name} is not set"
      value -> value
    end
  end
end
