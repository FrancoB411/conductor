defmodule Conductor.Adapters.AISession.ClaudeCode.Engineers do
  @moduledoc """
  The running Engineers of Claude Code, each with its Card and its `tmux` session (conductor#53, conductor#107), and
  the renewal of the Claude login of each one's Linux user. The state of each one comes from its hooks, through the
  API (conductor#121), not from here.

  An Engineer runs as its Card's Linux user (`ClaudeCode.Place`): each home `<homes>/card-<repo>-<n>` that holds the
  report of the session end of this Adapter (`ClaudeCode.CardHome`), and whose user's `tmux` server has the session.
  One call of `sudo` for each home reads both. A user that another tool made has no such script, so it is not listed.
  No Engineer runs on the `tmux` server of Conductor's own user (conductor#273).
  """

  alias Conductor.Adapters.AISession.ClaudeCode.CardHome
  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Adapters.AISession.ClaudeCode.Claude
  alias Conductor.Adapters.AISession.ClaudeCode.Place
  alias Conductor.Scope

  require Logger

  # The command of a Card's user that exits 0 when the user's home holds the script $1 and its tmux server has the
  # session $2; it exits 66 when not.
  @running ~S(test -f "$1" && tmux has-session -t "=$2" 2>/dev/null || exit 66; exit 0)

  @doc """
  The session `card-<repo>-<n>` of each running Engineer. A name that does not end in `-<digits>` after a repo name is
  not a Card's, so it is not listed. The name is lowercase, so the Adapter gives no Card: the Engineers Sensor reads
  the Card of each name with the Board's Cards (conductor#327).
  """
  @spec list(Path.t()) :: [String.t()]
  def list(homes),
    do: homes |> card_users() |> Enum.map(fn {_key, user} -> user end) |> Enum.sort()

  @doc """
  Writes the Claude login of Conductor's user again into the home of each running Engineer's Linux user
  (`ClaudeCode.Claude.write_login/1`), so each Engineer keeps a login that holds. A write that fails is logged; the next
  change of the login writes it again, and so does the restart of an Engineer that lost its login (conductor#564).
  """
  @spec renew_logins(Path.t()) :: :ok
  def renew_logins(homes) do
    for {key, _user} <- card_users(homes) do
      with {:error, reason} <- Claude.write_login(key),
           do:
             Logger.warning(
               "The Claude login of the Engineer of #{key} was not renewed: #{inspect(reason)}"
             )
    end

    :ok
  end

  # The folder of the homes comes from the app's config.
  # sobelow_skip ["Traversal.FileModule"]
  defp card_users(homes) do
    case File.ls(homes) do
      {:ok, names} ->
        for user <- names,
            key = key(user),
            running?(key),
            do: {key, user}

      {:error, _reason} ->
        []
    end
  end

  # The key of the Linux user `user` for the functions of the Adapter that take a Card: the Card as the name writes it,
  # in lowercase. The Adapter only builds the same name from it again (`Conductor.Scope.engineer_name/1`), so it needs
  # no Board's Card; it never gives this key out as a Card. Nil for a user of no Engineer.
  defp key(user), do: Scope.card_of(user, [])

  # True when the Engineer of `card` runs.
  defp running?(card) do
    args = ["-c", @running, "sh", CardHome.script(card, "session_end.exs"), Place.session(card)]
    match?({:ok, _out}, CardUser.run(card, {:sh, args}))
  end
end
