defmodule Conductor.Adapters.Engineer.ClaudeCode.Hook do
  @moduledoc """
  The scripts of a Claude Code session that call the API, and the arguments that name the API:

  - the hook of the tool policy (guides/architecture/tool-policy.md, section 3; conductor#72): the script
    `priv/adapters/claude_code/api_hook.sh` and the command line that the settings of a session give Claude Code to
    run it;
  - the report of the end of an Engineer session (guides/architecture/tool-policy.md, section 5; conductor#117): the
    script `priv/adapters/claude_code/session_end.exs`, which the session wrapper runs when `claude` ends, and which
    sends the end of the session to the API.

  Each script goes to `<folder>/.hooks/`, beside the clones, so a Deploy that moves the copy of Conductor leaves the
  path in each settings file and each tmux command whole. Each script gets each address of the API (`api_urls`) and the
  share of the whole wait (`hook_secs`) that each address gets.

  **Bound:** two scripts in `<folder>/.hooks`, of a few KB each, after any number of Card runs
  (guides/architecture/capacity.md).

  **Remover:** none needed: each install writes the same files again.
  """

  @scripts ["api_hook.sh", "session_end.exs"]

  @doc """
  Copies the script `file` of this copy of Conductor, the hook `api_hook.sh` or the report `session_end.exs`, to
  `<folder>/.hooks/<file>` of `config`, and gives its path.
  """
  @spec install(keyword(), String.t()) :: {:ok, Path.t()} | {:error, File.posix()}
  # The path comes from the app's config and a fixed file name, never from a request.
  # sobelow_skip ["Traversal.FileModule"]
  def install(config, file \\ "api_hook.sh") when file in @scripts do
    target = Path.join([Keyword.fetch!(config, :folder), ".hooks", file])
    source = Application.app_dir(:conductor, Path.join("priv/adapters/claude_code", file))

    with :ok <- File.mkdir_p(Path.dirname(target)),
         :ok <- File.cp(source, target),
         :ok <- File.chmod(target, 0o755),
         do: {:ok, target}
  end

  @doc """
  The command line that runs the hook `script` for the API route `route` with the token file `token_file`, by
  `config`.
  """
  @spec command(Path.t(), String.t(), Path.t(), keyword()) :: String.t()
  def command(script, route, token_file, config),
    do: Enum.map_join([script, route, token_file | api_args(config)], " ", &quote_arg/1)

  @doc """
  The arguments that name the API to a script, by `config`: the seconds that it waits for each address, its share of
  the whole wait, then each address in order.
  """
  @spec api_args(keyword()) :: [String.t()]
  def api_args(config) do
    urls = Keyword.fetch!(config, :api_urls)
    seconds = Float.round(Keyword.fetch!(config, :hook_secs) / length(urls), 2)
    ["#{seconds}" | urls]
  end

  # Each part in single quotes, since the paths come from config.
  defp quote_arg(text), do: "'" <> String.replace(text, "'", ~S('\'')) <> "'"
end
