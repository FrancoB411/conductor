defmodule Conductor.Adapters.Reviewer.ClaudeCode do
  @moduledoc """
  The Reviewer module of Claude Code (conductor#165). It runs one bounded call of `claude` in print mode, in a new
  empty folder that it removes after: one turn (`--max-turns 1`), no tools (`--tools ""`), no saved session
  (`--no-session-persistence`), and its answer as JSON (`--output-format json`). The prompt goes in as the system
  prompt from a file in that folder (`--system-prompt-file`), so a large diff never meets the length limit of one
  argument; the ask is the one message.

  `timeout` from coreutils limits the call to `timeout_secs` seconds, and kills `claude` `kill_after_secs` seconds
  (its grace time) after that when it has not quit. A call that runs out of time gives `{:error, :timeout}`.

  The model is the `model` of the config, the Engineer's model when it names none: `claude` then uses its default,
  and the answer names the model that wrote it.

  The module builds the command as a program and its argument list, with no shell.

  Config (`config :conductor, Conductor.Adapters.Reviewer.ClaudeCode`): `claude` (the program), `timeout_secs`,
  `kill_after_secs` and `model`, with fixed defaults in config/config.exs.

  **Bound:** one folder with one prompt file for each review that runs, at most the size of the prompt, a few MB with a
  large diff. No folder stays after its review (guides/architecture/capacity.md).

  **Remover:** `review/3` deletes the folder when the call ends, also when it fails.
  """

  @behaviour Conductor.Adapters.Reviewer

  # The exit codes of `timeout` when the time ran out: 124 when TERM ended the call, 137 (128 + 9) when `timeout` had to
  # send KILL after `--kill-after`.
  @timed_out [124, 137]

  @impl true
  @doc "Runs one review with `prompt` as the system prompt and `ask` as the message; one turn, no tools, a time limit."
  @spec review(String.t(), String.t(), String.t()) ::
          {:ok, Conductor.Adapters.Reviewer.answer()} | {:error, term()}
  def review(_card, prompt, ask) do
    {folder, file} = write_prompt(prompt)

    try do
      case System.cmd("timeout", arguments(file, ask), cd: folder) do
        {out, 0} -> answer(out)
        {_out, code} when code in @timed_out -> {:error, :timeout}
        {out, code} -> {:error, {:claude, code, String.trim(out)}}
      end
    after
      File.rm_rf!(folder)
    end
  end

  # Writes `prompt` to a file in a new empty folder, and gives the folder and the file. The only file writes of the
  # module. Conductor builds both paths from the system's temp folder and a unique number, never from outside input.
  # Sobelow flags each `File` call with a path that is not a fixed string, and cannot see this, so the skip names these
  # writes only.
  # sobelow_skip ["Traversal.FileModule"]
  defp write_prompt(prompt) do
    folder =
      Path.join(System.tmp_dir!(), "conductor-review-#{System.unique_integer([:positive])}")

    File.mkdir_p!(folder)
    file = Path.join(folder, "prompt.md")
    File.write!(file, prompt)
    {folder, file}
  end

  # The arguments of `timeout`: its limits, then `claude` and its flags, the prompt file and the ask.
  defp arguments(file, ask) do
    model = if model = setting(:model), do: ["--model", model], else: []

    ["--kill-after=#{setting(:kill_after_secs)}", "#{setting(:timeout_secs)}", setting(:claude)] ++
      ~w(-p --max-turns 1 --tools) ++
      [""] ++
      ~w(--no-session-persistence --output-format json --system-prompt-file) ++
      [file] ++ model ++ [ask]
  end

  # The JSON answer of print mode: the text of the result, and the model that wrote it.
  defp answer(out) do
    case Jason.decode(out) do
      {:ok, %{"is_error" => false, "result" => text} = json} ->
        {:ok, %{text: text, model: model(json)}}

      {:ok, json} ->
        {:error, {:claude, json["subtype"], json["result"]}}

      {:error, _reason} ->
        {:error, {:claude, :not_json, String.slice(out, 0, 500)}}
    end
  end

  defp model(%{"modelUsage" => %{} = usage}) when map_size(usage) > 0,
    do: Enum.join(Enum.sort(for {model, _usage} <- usage, do: model), ",")

  defp model(_json), do: setting(:model) || "default"

  defp setting(key),
    do: :conductor |> Application.fetch_env!(__MODULE__) |> Keyword.fetch!(key)
end
