defmodule Conductor.Adapters.AISession.ClaudeCode.Engineers do
  @moduledoc """
  The running Engineers of Claude Code, each with its Card, its `tmux` session and its state line (conductor#53,
  conductor#107), and the renewal of the Claude login of each one's Linux user.

  An Engineer runs as its Card's Linux user (`ClaudeCode.Place`): each home `<homes>/card-<repo>-<n>` that holds the
  hooks file of this Adapter, and whose user's `tmux` server has the session. One call of `sudo` for each home reads
  both and the state line. A user that another tool made has no such hooks file, so it is not listed. An Engineer that
  a copy of Conductor before conductor#107 started runs on the `tmux` server of Conductor's own user.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Adapters.AISession.ClaudeCode.Claude
  alias Conductor.Adapters.AISession.ClaudeCode.Place
  alias Conductor.Adapters.AISession.ClaudeCode.Programs
  alias Conductor.Adapters.AISession.ClaudeCode.Settings

  require Logger

  # The command of a Card's user that prints its state line when the user's home holds the hooks file $1 and its tmux
  # server has the session $2; it exits 66 when not. $3 is the state file.
  @line ~S(test -f "$1" && tmux has-session -t "=$2" 2>/dev/null || exit 66; cat "$3" 2>/dev/null; exit 0)

  @doc """
  Each running Engineer, with its Card, its session `card-<repo>-<n>` and its state line, or nil before the first line.
  A name that does not end in `-<digits>` after a repo name is not a Card's, so it is not listed.
  """
  @spec list(Path.t()) :: [{String.t(), String.t(), String.t() | nil}]
  def list(homes), do: Enum.sort(card_users(homes) ++ conductor())

  @doc """
  Writes the Claude login of Conductor's user again into the home of each running Engineer's Linux user
  (`ClaudeCode.Claude.write_login/1`), so each Engineer keeps a login that holds. A write that fails is logged, and the
  next call writes it again.
  """
  @spec renew_logins(Path.t()) :: :ok
  def renew_logins(homes) do
    for {card, _session, _line} <- card_users(homes) do
      with {:error, reason} <- Claude.write_login(card),
           do:
             Logger.warning(
               "The Claude login of the Engineer of #{card} was not renewed: #{inspect(reason)}"
             )
    end

    :ok
  end

  # The folder of the homes comes from the app's config.
  # sobelow_skip ["Traversal.FileModule"]
  defp card_users(homes) do
    case File.ls(homes) do
      {:ok, names} ->
        for "card-" <> name = user <- names,
            name =~ ~r/\A.+-\d+\z/,
            card = card_of(name),
            line <- line(card),
            do: {card, user, line}

      {:error, _reason} ->
        []
    end
  end

  # The state line of the Engineer of `card` in a list, [nil] before the first line, or [] when it does not run.
  defp line(card) do
    dir = Place.dir(card, {:card, card})
    args = ["-c", @line, "sh", dir <> ".settings.json", Place.session(card), dir <> ".state"]

    case CardUser.run(card, {:sh, args}) do
      {:ok, ""} -> [nil]
      {:ok, text} -> [String.trim(text)]
      {:error, _reason} -> []
    end
  end

  # The Card of the name `<repo>-<digits>`: the number follows the last `-`, as a repo name may hold a `-`.
  defp card_of(name), do: String.replace(name, ~r/-(\d+)\z/, "#\\1")

  # The Engineers that run as the Linux user of Conductor, on its own `tmux` server.
  defp conductor do
    case Programs.run({:tmux, ["list-sessions", "-F", "\#{session_name}"]}) do
      {:ok, out} ->
        for "card-" <> name = session <- String.split(out, "\n", trim: true),
            name =~ ~r/\A.+-\d+\z/,
            card = card_of(name),
            Place.user(card) == :conductor,
            do:
              {card, session,
               Settings.state_line(Place.dir(card, :conductor) <> ".state", :conductor)}

      {:error, _reason} ->
        []
    end
  end
end
