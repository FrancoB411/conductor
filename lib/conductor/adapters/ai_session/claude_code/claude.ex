defmodule Conductor.Adapters.AISession.ClaudeCode.Claude do
  @moduledoc """
  The Claude Code of a Card's Linux user (conductor#107): Conductor's user copies its own into that user's home, as
  the Card's user cannot open any file of Conductor's user (`ClaudeCode.CardFiles`):

  - the `claude` program, at `~/.local/bin/claude`, when the home has none of the same size (`program/1`);
  - the Claude login (`claude_login`), without its refresh token (`write_login/1`). A refresh rotates the refresh
    token, so two copies that each kept it would log each other out. A running Claude Code reads the file again after
    a refused call, so a new copy renews the session in place: `ClaudeCode.Engineers.renew_logins/0` writes it again;
  - `~/.claude.json`, with the MCP servers and the two login ids (account and organization) of Conductor's own
    `claude_settings`, the onboarding seen, and the answers to Claude Code's one-time dialogs for the clone
    (`settings/2`, `ClaudeCode.Settings`).

  **Bound:** the `claude` program (about 200 MB) and two files of a few KB in each Card's home
  (guides/architecture/capacity.md).

  **Remover:** the removal of the Card's Linux user with its home, at the Stop of the Engineer.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.CardFiles
  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Adapters.AISession.ClaudeCode.Config
  alias Conductor.Adapters.AISession.ClaudeCode.Settings

  # The ids of the login that Remote Control needs: with no organization id it fetches it once at its start, and when
  # that one fetch fails it does not register, so nobody sees the session. No name, email or token is copied.
  @login_ids ["accountUuid", "organizationUuid"]

  @doc """
  Copies Conductor's program of the AI Coding Tool (`Config.program/0`) into the home of the Linux user of `card`, as
  `~/.local/bin/claude`, unless it has one of that size.
  """
  @spec program(String.t()) :: :ok | {:error, term()}
  def program(card) do
    target = Path.join(CardUser.home(card), ".local/bin/claude")

    case System.find_executable(Config.program()) do
      nil ->
        {:error,
         "no #{Config.program()} on the PATH of Conductor (AI_TOOL_PROGRAM, or claude): each Engineer runs a copy of it"}

      source ->
        size = File.stat!(source).size

        if CardUser.run(card, {:stat, ["-c", "%s", target]}) == {:ok, "#{size}\n"},
          do: :ok,
          else: CardFiles.put(card, target, {:file, source}, 0o755)
    end
  end

  @doc """
  Writes the Claude login of Conductor's user (`claude_login`) into the home of the Linux user of `card`, without its
  refresh token. With no login file, it writes nothing.
  """
  @spec write_login(String.t()) :: :ok | {:error, term()}
  # The path comes from the app's config, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  def write_login(card) do
    source = Path.expand(Config.setting(:claude_login))

    with {:ok, text} <- File.read(source),
         {:ok, %{} = login} <- Jason.decode(text) do
      target = Path.join(CardUser.home(card), ".claude/.credentials.json")
      CardFiles.put(card, target, Jason.encode!(no_refresh(login)), 0o600)
    else
      {:error, :enoent} -> :ok
      {:ok, _other} -> {:error, {:claude_login, source, :not_a_login}}
      {:error, reason} -> {:error, {:claude_login, source, reason}}
    end
  end

  defp no_refresh(%{"claudeAiOauth" => %{} = oauth} = login),
    do: %{login | "claudeAiOauth" => Map.delete(oauth, "refreshToken")}

  defp no_refresh(login), do: login

  @doc """
  Writes `~/.claude.json` of the Linux user of `card`, whose clone is `dir`: the MCP servers and the login ids of
  Conductor's own settings file `claude_settings`, the onboarding seen, and the answers to the one-time dialogs.
  """
  @spec settings(String.t(), Path.t()) :: :ok | {:error, term()}
  def settings(card, dir) do
    path = Path.join(CardUser.home(card), ".claude.json")

    with {:ok, own, _mode} <-
           Settings.read(Path.expand(Config.setting(:claude_settings)), :conductor),
         do: Settings.accept_dialogs(path, dir, {:card, card}, values(own))
  end

  # The values of Conductor's own ~/.claude.json that the home of a Card's user gets.
  defp values(%{} = own) do
    ids = Map.take(Map.get(own, "oauthAccount") || %{}, @login_ids)

    servers = %{
      "hasCompletedOnboarding" => true,
      "mcpServers" => Map.get(own, "mcpServers") || %{}
    }

    if map_size(ids) == length(@login_ids),
      do: Map.put(servers, "oauthAccount", ids),
      else: servers
  end

  defp values(_other), do: %{"hasCompletedOnboarding" => true}
end
