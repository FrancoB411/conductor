defmodule Conductor.Adapters.AISession.ClaudeCode.Hook do
  @moduledoc """
  The scripts of a Claude Code session that call the API, and the arguments that name the API:

  - the hook of the tool policy (guides/architecture/tool-policy.md, section 3; conductor#72): the script
    `priv/adapters/claude_code/api_hook.sh` and the command line that the settings of a session give Claude Code to
    run it;
  - the report of the end of an Engineer session (guides/architecture/tool-policy.md, section 5; conductor#117): the
    script `priv/adapters/claude_code/session_end.exs`, which the session wrapper runs when `claude` ends, and which
    sends the end of the session to the API.

  The TechLead's hook goes to `<folder>/.hooks/`, beside the clones, so a Deploy that moves the copy of Conductor
  leaves the path in each settings file whole (`install/1`). Each Engineer gets its own copy of both scripts in the
  home of its Card's Linux user, `~/.hooks/` (`ClaudeCode.CardHome`, conductor#107), as that user cannot open the
  Engineer folder. Each script gets the address of the API (`api_urls`): the front door, port 4010, which leads to the
  copy that holds the lock (conductor#132). The list form stays, as the tests give their own server; each address gets
  its share of the whole wait (`hook_secs`).

  **Bound:** two scripts in `<folder>/.hooks`, and two in each Card's home, of a few KB each
  (guides/architecture/capacity.md).

  **Remover:** none needed: each install writes the same files again, and a Card's copies go with its home.
  """

  @scripts ["api_hook.sh", "session_end.exs"]

  @doc """
  Copies the hook `api_hook.sh` of this copy of Conductor to `<folder>/.hooks/api_hook.sh` of `config`, and gives its
  path.
  """
  @spec install(keyword()) :: {:ok, Path.t()} | {:error, File.posix()}
  # The path comes from the app's config and a fixed file name, never from a request.
  # sobelow_skip ["Traversal.FileModule"]
  def install(config) do
    target = Path.join([Keyword.fetch!(config, :folder), ".hooks", "api_hook.sh"])

    with :ok <- File.mkdir_p(Path.dirname(target)),
         :ok <- File.cp(source("api_hook.sh"), target),
         :ok <- File.chmod(target, 0o755),
         do: {:ok, target}
  end

  @doc "The scripts of a session: `api_hook.sh` and `session_end.exs`."
  @spec scripts() :: [String.t()]
  def scripts, do: @scripts

  @doc "The script `file` of this copy of Conductor, in `priv/adapters/claude_code/`."
  @spec source(String.t()) :: Path.t()
  def source(file) when file in @scripts,
    do: Application.app_dir(:conductor, Path.join("priv/adapters/claude_code", file))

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
