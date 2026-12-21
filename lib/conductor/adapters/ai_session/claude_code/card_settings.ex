defmodule Conductor.Adapters.AISession.ClaudeCode.CardSettings do
  @moduledoc """
  The `~/.claude.json` of a Card's Linux user, and the header script of the Gitea MCP server that it names
  (`ClaudeCode.Claude.settings/2`; conductor#107, conductor#623):

  - `~/.claude.json` holds the MCP servers and the two login ids (account and organization) of Conductor's own
    `claude_settings`, the onboarding seen, and the answers to Claude Code's one-time dialogs for the clone
    (`ClaudeCode.Settings`);
  - the `headersHelper` of each MCP server that runs a `gitea-mcp-headers.sh` names the copy of this copy of Conductor
    at `~/.hooks/gitea-mcp-headers.sh`, so no Card user needs a file outside Conductor's repo.

  **Bound:** two files of a few KB in each Card's home (guides/architecture/capacity.md).

  **Remover:** the removal of the Card's Linux user with its home, at the Stop of the Engineer.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.CardFiles
  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Adapters.AISession.ClaudeCode.Config
  alias Conductor.Adapters.AISession.ClaudeCode.Settings

  # The ids of the login that Remote Control needs: with no organization id it fetches it once at its start, and when
  # that one fetch fails it does not register, so nobody sees the session. No name, email or token is copied.
  @login_ids ["accountUuid", "organizationUuid"]

  # The header script of the Gitea MCP server, in `priv/adapters/shell/` of this copy of Conductor.
  @headers_script "gitea-mcp-headers.sh"

  @doc """
  Writes `~/.claude.json` of the Linux user of `card`, whose clone is `dir`, from Conductor's own settings file
  `claude_settings`, then the header script of the Gitea MCP server. Stops at the first step that fails.
  """
  @spec write(String.t(), Path.t()) :: :ok | {:error, term()}
  def write(card, dir) do
    path = Path.join(CardUser.home(card), ".claude.json")

    with {:ok, own, _mode} <-
           Settings.read(Path.expand(Config.setting(:claude_settings)), :conductor),
         :ok <- Settings.accept_dialogs(path, dir, {:card, card}, values(own, card)),
         do: headers_script(card)
  end

  # Writes the header script of this copy of Conductor into the home of the Linux user of `card`.
  defp headers_script(card) do
    source = Application.app_dir(:conductor, Path.join("priv/adapters/shell", @headers_script))
    CardFiles.put(card, headers_path(card), {:file, source}, 0o755)
  end

  defp headers_path(card), do: Path.join([CardUser.home(card), ".hooks", @headers_script])

  # The values of Conductor's own ~/.claude.json that the home of a Card's user gets.
  defp values(%{} = own, card) do
    ids = Map.take(Map.get(own, "oauthAccount") || %{}, @login_ids)

    servers = %{
      "hasCompletedOnboarding" => true,
      "mcpServers" => own |> Map.get("mcpServers") |> card_servers(card)
    }

    if map_size(ids) == length(@login_ids),
      do: Map.put(servers, "oauthAccount", ids),
      else: servers
  end

  defp values(_other, _card), do: %{"hasCompletedOnboarding" => true}

  # The MCP servers of Conductor's own ~/.claude.json, with each `headersHelper` that runs a `gitea-mcp-headers.sh` set
  # to the copy in the home of the Card's user.
  defp card_servers(%{} = servers, card),
    do: Map.new(servers, fn {name, server} -> {name, card_server(server, card)} end)

  defp card_servers(_none, _card), do: %{}

  defp card_server(%{"headersHelper" => helper} = server, card) when is_binary(helper) do
    if Path.basename(helper) == @headers_script,
      do: %{server | "headersHelper" => headers_path(card)},
      else: server
  end

  defp card_server(server, _card), do: server
end
