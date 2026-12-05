defmodule Conductor.Adapters.Engineer.ClaudeCode.Hook do
  @moduledoc """
  The hook of the tool policy in a Claude Code session (guides/architecture/tool-policy.md, section 3; conductor#72):
  the script `priv/adapters/claude_code/api_hook.sh` and the command line that the settings of a session give Claude
  Code to run it.

  The script goes to `<folder>/.hooks/api_hook.sh`, beside the clones, so a Deploy that moves the copy of Conductor
  leaves the path in each settings file whole. The command names the route of the API, the session's token file, each
  address of the API (`api_urls`) and the share of the hook's whole wait (`hook_secs`) that each address gets.

  **Bound:** one script in `<folder>/.hooks`, of a few KB, after any number of Card runs
  (guides/architecture/capacity.md).

  **Remover:** none needed: each install writes the same file again.
  """

  @doc """
  Copies the hook script of this copy of Conductor to `<folder>/.hooks/api_hook.sh` of `config`, and gives its path.
  """
  @spec install(keyword()) :: {:ok, Path.t()} | {:error, File.posix()}
  # The path comes from the app's config, never from a request.
  # sobelow_skip ["Traversal.FileModule"]
  def install(config) do
    target = Path.join([Keyword.fetch!(config, :folder), ".hooks", "api_hook.sh"])
    source = Application.app_dir(:conductor, "priv/adapters/claude_code/api_hook.sh")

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
  def command(script, route, token_file, config) do
    urls = Keyword.fetch!(config, :api_urls)
    seconds = Float.round(Keyword.fetch!(config, :hook_secs) / length(urls), 2)
    Enum.map_join([script, route, token_file, "#{seconds}" | urls], " ", &quote_arg/1)
  end

  # Each part in single quotes, since the paths come from config.
  defp quote_arg(text), do: "'" <> String.replace(text, "'", ~S('\'')) <> "'"
end
