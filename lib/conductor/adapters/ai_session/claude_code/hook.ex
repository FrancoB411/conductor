defmodule Conductor.Adapters.AISession.ClaudeCode.Hook do
  @moduledoc """
  The scripts of a Claude Code session that call the API, and the arguments that name the API:

  - the hook of the tool policy (guides/architecture/tool-policy.md, section 3; conductor#72): the script
    `priv/adapters/claude_code/api_hook.sh` and the command line that the settings of a session give Claude Code to
    run it;
  - the report of the end of an Engineer session (guides/architecture/tool-policy.md, section 5; conductor#117): the
    script `priv/adapters/claude_code/session_end.exs`, which the session wrapper runs when `claude` ends, and which
    sends the end of the session to the API;
  - the share of the workstation of each run of an Engineer (guides/architecture/capacity.md; conductor#456): the
    script `priv/adapters/claude_code/heavy_run.sh`, which the shims `mix` and `make` run (`ClaudeCode.HeavyRun`), and
    which reads the share from the API;
  - the `conductor` MCP server of the TechLead's session (conductor#311) and of each Engineer's session
    (conductor#341): the API's MCP route, `/api/mcp`, so each session calls Conductor's Commands and Queries as tools
    of Claude Code with its own token. `conductor_server/1` writes the TechLead's MCP config,
    `<folder>/.hooks/conductor-mcp.json`; `ClaudeCode.CardHome` writes an Engineer's, `~/.hooks/conductor-mcp.json` in
    the home of its Card's user, with `mcp_config/2`. `flags/1` gives the `claude` flags that load it and allow its
    tools with no permission dialog: the API's Authorizer decides each call. The server sends the session's token with
    Claude Code's own header option, `headersHelper`: Claude Code runs its command line and sends the JSON object that
    it prints as the headers of each request, as the Gitea MCP server gets its token. This module builds that command line in its
    code (guides/architecture/modules.md, section 7). The token goes from the token file to the request: the model
    never sees it, and no command that the model types names the token folder.

  The TechLead's hook goes to `<folder>/.hooks/`, beside the clones, so a Deploy that moves the copy of Conductor
  leaves the path in each settings file whole (`install/1`). Each Engineer gets its own copy of both scripts in the
  home of its Card's Linux user, `~/.hooks/` (`ClaudeCode.CardHome`, conductor#107), as that user cannot open the
  Engineer folder. Each script gets the address of the API (`api_urls`): the front door, port 4010, which leads to the
  copy that holds the lock (conductor#132). The list form stays, as the tests give their own server; each address gets
  its share of the whole wait (`hook_secs`).

  **Bound:** two scripts and the MCP config in `<folder>/.hooks`, and three scripts and the MCP config in each Card's
  home, of a few KB each
  (guides/architecture/capacity.md).

  **Remover:** none needed: each install writes the same files again, and a Card's copies go with its home.
  """

  @scripts ["api_hook.sh", "session_end.exs", "heavy_run.sh"]
  @mcp_config "conductor-mcp.json"
  @server "conductor"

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

  @doc """
  The scripts of a session: `api_hook.sh`, `session_end.exs`, and `heavy_run.sh`, which the shims `mix` and `make` of
  an Engineer run (`ClaudeCode.HeavyRun`, conductor#456).
  """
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

  @doc """
  Writes the MCP config of the TechLead's `conductor` server into the folder of the TechLead's hook, by `config`, and
  gives the `claude` flags that load it and allow its tools (`flags/1`).
  """
  @spec conductor_server(keyword()) :: {:ok, [String.t()]} | {:error, term()}
  # The path comes from the app's config and a fixed file name, never from a request.
  # sobelow_skip ["Traversal.FileModule"]
  def conductor_server(config) do
    path = Path.join([Keyword.fetch!(config, :folder), ".hooks", @mcp_config])

    with :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(path, mcp_config(config, Conductor.Tokens.tech_lead_file())),
         do: {:ok, flags(path)},
         else: ({:error, reason} -> {:error, {path, reason}})
  end

  @doc """
  The JSON text of the MCP config of a `conductor` server that reaches the API with the token in `token_file`, by
  `config`: the TechLead's (`conductor_server/1`), or an Engineer's in the home of its Card's user
  (`ClaudeCode.CardHome`, conductor#341). The address is the first of `api_urls`: the front door (conductor#132).
  """
  @spec mcp_config(keyword(), Path.t()) :: String.t()
  def mcp_config(config, token_file) do
    server = %{
      "type" => "http",
      "url" => hd(Keyword.fetch!(config, :api_urls)) <> "/api/mcp",
      "headersHelper" => headers_helper(token_file)
    }

    Jason.encode!(%{"mcpServers" => %{@server => server}}, pretty: true)
  end

  @doc "The name of the MCP config file of a `conductor` server, in a folder `.hooks`."
  @spec mcp_config_file() :: String.t()
  def mcp_config_file, do: @mcp_config

  @doc """
  The `claude` flags that load the MCP config at `path` and allow the tools of its `conductor` server with no
  permission dialog: the API's Authorizer decides each call. Each flag holds its value after `=`, so no flag takes the
  first prompt as its value.
  """
  @spec flags(Path.t()) :: [String.t()]
  def flags(path), do: ["--mcp-config=" <> path, "--allowedTools=mcp__" <> @server]

  # The command line that prints the header of the token in `token_file`: `{"Authorization":"Bearer <token>"}`. The
  # token is the text of a Phoenix token, which needs no JSON escape. An Engineer runs as its Card's Linux user, so it
  # reads only its own token file (conductor#107).
  # shortcut: [sc-0b7c4e91] the TechLead runs as the Linux user of Conductor, so its session can read the token file
  # that this header option reads; the upgrade path is the TechLead's own Linux user, conductor#271
  defp headers_helper(token_file),
    do: ~S|printf '{"Authorization":"Bearer %s"}' "$(cat | <> quote_arg(token_file) <> ~S|)"|

  # Each part in single quotes, since the paths come from config.
  defp quote_arg(text), do: "'" <> String.replace(text, "'", ~S('\'')) <> "'"
end
