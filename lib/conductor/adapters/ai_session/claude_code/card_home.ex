defmodule Conductor.Adapters.AISession.ClaudeCode.CardHome do
  @moduledoc """
  Fills the home of a Card's Linux user before each start of its Engineer (conductor#107). That user cannot open any
  file of Conductor's user, so the Card's user writes into its home a copy of each file its Engineer needs
  (`ClaudeCode.CardFiles`):

  - the files `home_files` of the config, from the home of Conductor's user, at the same paths: the git identity, the
    keys and the settings of `ssh`, and the token of the Gitea MCP server;
  - its Claude Code: the program, the login, `~/.claude.json` and the header script of the Gitea MCP server
    (`ClaudeCode.Claude`);
  - the hook script and the report of the session end (`ClaudeCode.Hook`), in `~/.hooks/`;
  - the MCP config of its `conductor` server, `~/.hooks/conductor-mcp.json`, which sends its own token (conductor#341);
  - a new Engineer token of the Card (`Conductor.Tokens.engineer/1`), in `~/.tokens/<repo>-<n>`, mode 600.

  **Bound:** a few files of a few KB, the files of `home_files` and those of `ClaudeCode.Claude` in each home
  (guides/architecture/capacity.md).

  **Remover:** `delete/1`, the deletion of the Card's Linux user with its home, at every end of the Card's work
  (conductor#478).
  """

  alias Conductor.Adapters.AISession.ClaudeCode.CardFiles
  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Adapters.AISession.ClaudeCode.Claude
  alias Conductor.Adapters.AISession.ClaudeCode.Hook

  @doc """
  Makes the Linux user of `card` with its home when it is not there (`CardUser.create/1`), then writes the files of
  the Engineer of `card`, whose clone is `dir`, into that home, by `config`. Stops at the first step that fails.
  """
  @spec write(String.t(), Path.t(), keyword()) :: :ok | {:error, term()}
  def write(card, dir, config) do
    with :ok <- CardUser.create(card),
         :ok <- CardFiles.unpack(card, System.user_home!(), Keyword.get(config, :home_files, [])),
         :ok <- Claude.program(card),
         :ok <- Claude.write_login(card),
         :ok <- Claude.settings(card, dir),
         :ok <- scripts(card),
         :ok <-
           CardFiles.put(card, mcp_config(card), Hook.mcp_config(config, token_file(card)), 0o600),
         do: CardFiles.put(card, token_file(card), Conductor.Tokens.engineer(card), 0o600)
  end

  @doc """
  Deletes the Linux user of `card` with its home and all it holds, its clone too (`CardUser.delete/1`): the pair of the
  make in `write/3`, so the Adapter reaches both through this module.
  """
  @spec delete(String.t()) :: :ok | {:error, term()}
  defdelegate delete(card), to: CardUser

  @doc """
  The `claude` flags that load the MCP config of the `conductor` server of the Engineer of `card`,
  `~/.hooks/conductor-mcp.json` in the home of its Linux user, and allow its tools (`Hook.flags/1`, conductor#341).
  """
  @spec mcp_flags(String.t()) :: [String.t()]
  def mcp_flags(card), do: Hook.flags(mcp_config(card))

  # The MCP config of the `conductor` server of the Engineer of `card` (`ClaudeCode.Hook.mcp_config/2`).
  defp mcp_config(card), do: Path.join([CardUser.home(card), ".hooks", Hook.mcp_config_file()])

  @doc "The token file of the Engineer of `card`, in the home of its Linux user: `~/.tokens/<repo>-<n>`."
  @spec token_file(String.t()) :: Path.t()
  def token_file(card),
    do: Path.join([CardUser.home(card), ".tokens", CardUser.dash(card)])

  @doc "The copy of the script `file` (`ClaudeCode.Hook`) in the home of the Linux user of `card`."
  @spec script(String.t(), String.t()) :: Path.t()
  def script(card, file), do: Path.join([CardUser.home(card), ".hooks", file])

  defp scripts(card) do
    Enum.reduce_while(Hook.scripts(), :ok, fn file, :ok ->
      case CardFiles.put(card, script(card, file), {:file, Hook.source(file)}, 0o755) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end
end
