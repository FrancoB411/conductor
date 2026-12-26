defmodule Conductor.CiJob do
  @moduledoc """
  A stand-in for the CI runner that runs one job of `.gitea/workflows/pr-qa.yml` in a clone (conductor#776). It reads
  the `if:` of each step as the runner does. It runs the steps that decide what the job checks as they are, with
  `sh -e`: `run/3` lists them. A folder stands in for the CI cache. Each other step only counts as run, and passes
  unless `:red` names it.
  """

  alias Conductor.PrQa

  # The steps that run as they are.
  @real [
    "Code changed?",
    "Broken-copy inputs changed?",
    "The inputs of this job",
    "The same inputs passed before",
    "These inputs passed"
  ]

  @expression ~r/.\{\{\s*(.+?)\s*\}\}/

  @doc """
  Runs the job `job` in the clone `ci`. `opts`:

    * `:cache` - the folder of the CI cache
    * `:tmp` - a folder for the home and the outputs of this run, which starts empty
    * `:run` - the number of the run
    * `:event` - "pull_request" by default
    * `:red` - the name of a step that fails
    * `:cancel` - the name of a step at which a new push cancels the run

  Returns `%{passed?: boolean, ran: [name], log: text}`. `ran` holds the name, or the action, of each step that ran.
  """
  def run(job, ci, opts) do
    home = Path.join(opts[:tmp], "#{job}-#{opts[:run]}")
    File.mkdir_p!(home)

    context = %{
      "needs.image.outputs.tag" => "conductor-ci:1",
      "github.repository" => "dendral/conductor",
      "gitea.event_name" => Keyword.get(opts, :event, "pull_request")
    }

    state = %{context: context, status: :green, ran: [], log: "", home: home, ci: ci, job: job}
    state = Enum.reduce(PrQa.steps!(job), state, &step(&1, &2, opts))
    %{passed?: state.status == :green, ran: Enum.reverse(state.ran), log: state.log}
  end

  @doc """
  True when the runner runs a step with the `if:` text `condition`: terms joined by &&, each a compare of a value with a
  string, or a status call. A value that `context` lacks is the empty string. `status` is the state of the job:
  `:green`, `:red` or `:cancelled`. With no status call, the runner adds `success()`.
  """
  def if?(condition, context, status \\ :green) do
    terms = (condition || "success()") |> String.split("&&") |> Enum.map(&String.trim/1)
    terms = if Enum.any?(terms, &(&1 =~ ~r/\(\)\z/)), do: terms, else: ["success()" | terms]
    Enum.all?(terms, &term?(&1, context, status))
  end

  defp term?("always()", _context, _status), do: true
  defp term?("success()", _context, status), do: status == :green
  defp term?("failure()", _context, status), do: status == :red
  defp term?("cancelled()", _context, status), do: status == :cancelled

  defp term?(term, context, _status) do
    [_term, value, compare, literal] = Regex.run(~r/^([\w.-]+)\s*(==|!=)\s*'([^']*)'\z/, term)
    Map.get(context, value, "") == literal == (compare == "==")
  end

  defp step(step, state, opts) do
    if if?(step["if"], state.context, state.status), do: do_step(step, state, opts), else: state
  end

  defp name(step), do: step["name"] || step["uses"] || step["run"]

  # A function of its own: cover cannot compile `in` as a condition of the cond below.
  defp real?(name), do: name in @real

  defp do_step(step, state, opts) do
    name = name(step)
    state = %{state | ran: [name | state.ran]}

    cond do
      name == opts[:red] -> %{state | status: :red}
      name == opts[:cancel] -> %{state | status: :cancelled}
      real?(name) -> shell(step, state, opts)
      true -> cache(step["uses"], step, state, opts[:cache])
    end
  end

  defp cache("actions/cache/restore@v3", step, state, cache), do: restore(step, state, cache)
  defp cache("actions/cache/save@v4.1.2", step, state, cache), do: save(step, state, cache)
  defp cache(_uses, _step, state, _cache), do: state

  defp shell(step, state, opts) do
    output = Path.join(state.home, "github_output")
    File.write!(output, "")

    env = [
      {"HOME", state.home},
      {"GITHUB_OUTPUT", output},
      {"GITHUB_JOB", state.job},
      {"GITHUB_RUN_ID", to_string(opts[:run])},
      {"GITHUB_SHA", Conductor.TestGit.git!(state.ci, ["rev-parse", "HEAD"])}
      | for({key, value} <- step["env"] || %{}, do: {key, fill(value, state.context)})
    ]

    {out, code} = PrQa.sh(fill(step["run"], state.context), cd: state.ci, env: env)

    outputs =
      for {key, value} <- PrQa.read_outputs(output),
          into: %{},
          do: {"steps.#{step["id"]}.outputs.#{key}", value}

    %{
      state
      | status: if(code == 0, do: :green, else: :red),
        log: state.log <> out,
        context: Map.merge(state.context, outputs)
    }
  end

  # The cache holds a copy of the folder `path` of the step under its key.
  defp restore(step, state, cache) do
    entry = Path.join(cache, key!(step, state))
    if File.dir?(entry), do: File.cp_r!(entry, folder(step, state))
    hit = to_string(File.dir?(entry))
    put_in(state.context["steps.#{step["id"]}.outputs.cache-hit"], hit)
  end

  defp save(step, state, cache) do
    File.cp_r!(folder(step, state), Path.join(cache, key!(step, state)))
    state
  end

  defp folder(step, state), do: String.replace_prefix(step["with"]["path"], "~", state.home)

  defp key!(step, state) do
    key = fill(step["with"]["key"], state.context)
    if key == "", do: raise("the cache step has an empty key")
    key
  end

  defp fill(text, context),
    do: Regex.replace(@expression, text, fn _match, name -> Map.get(context, name, "") end)
end
