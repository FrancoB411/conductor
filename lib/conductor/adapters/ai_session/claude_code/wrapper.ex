defmodule Conductor.Adapters.AISession.ClaudeCode.Wrapper do
  @moduledoc """
  The session wrapper of an Engineer, and the token count of its session (conductor#117;
  guides/architecture/tool-policy.md, section 5; docs/decisions/20261205174840-session-wrapper.md).

  The wrapper is the program of each Engineer's tmux session. It keeps the start time, runs `claude`, keeps its exit
  code, runs the report `priv/adapters/claude_code/session_end.exs` with them, and ends with that exit code. The report
  sends the end to the API with the Card's token, and writes a report that the API did not take to the log of the
  session. The API then counts the tokens of the session with `token_use/3` (`ClaudeCode.Transcript`).

  The wrapper is one line of `sh`, not Elixir, for one job only Unix's own shell does here: `claude` stays in the
  foreground process group of the session's terminal, so it gets Ctrl-C, a resize (SIGWINCH) and the hang-up of
  `tmux kill-session` as it does with no wrapper. A BEAM starts each program of a port in a session of its own, with no
  controlling terminal, and cannot pass SIGWINCH on. Each trap is a handler, not an ignore, so `claude` keeps the
  default of each signal, and the wrapper still reports when a signal ends `claude`. Every other step is the report,
  in Elixir. `sh` and `elixir` come from the PATH of Conductor, by their full paths, as the tmux server may hold
  another PATH.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.Hook
  alias Conductor.Adapters.AISession.ClaudeCode.SessionUser
  alias Conductor.Adapters.AISession.ClaudeCode.Transcript

  # The line takes the seven arguments of the report (`elixir`, the report script, the Card, the token file, the log,
  # the seconds for each address and the addresses), then `claude` and its arguments.
  @line ~S|trap : HUP INT TERM QUIT; s=$(date +%s); e=$1 r=$2 c=$3 t=$4 l=$5 w=$6 u=$7; shift 7; | <>
          ~S|"$@"; x=$?; "$e" --erl +Bi "$r" "$c" "$t" "$l" "$w" "$u" "$s" "$x"; exit "$x"|

  @typedoc "The programs of the wrapper and the path of its report: `{sh, elixir, report}`."
  @type programs :: {Path.t(), Path.t(), Path.t()}

  @doc """
  The programs of the wrapper, with the report `report`, the copy of `session_end.exs` in the home of the Card's Linux
  user (`ClaudeCode.CardHome`): it finds `sh` and `elixir` on the PATH.
  """
  @spec programs(Path.t()) :: {:ok, programs()} | {:error, term()}
  def programs(report) do
    case {System.find_executable("sh"), System.find_executable("elixir")} do
      {sh, elixir} when is_binary(sh) and is_binary(elixir) ->
        {:ok, {sh, elixir, report}}

      _none ->
        {:error,
         "no sh or no elixir on the PATH: the session wrapper of each Engineer runs in them"}
    end
  end

  @doc """
  The program and the arguments of the session of `card` that run `command` (`claude` and its arguments) in the
  wrapper: the report reads the token file `token_file`, writes to the log `log`, and sends to the API of `config`.
  """
  @spec wrap(programs(), String.t(), {Path.t(), Path.t()}, [String.t()], keyword()) :: [
          String.t()
        ]
  def wrap({sh, elixir, report}, card, {token_file, log}, command, config) do
    [seconds | urls] = Hook.api_args(config)

    [sh, "-c", @line, "sh", elixir, report, card, token_file, log, seconds, Enum.join(urls, ",")] ++
      command
  end

  @doc """
  The tokens of the sessions that Claude Code ran in the clone `dir` since `since` (Unix seconds), from the
  transcripts in the folder `projects`, which `user` reads.
  """
  @spec token_use(Path.t(), Path.t(), integer(), SessionUser.t()) ::
          {:ok, Transcript.tokens()} | {:error, term()}
  def token_use(projects, dir, since, user),
    do: Transcript.token_use(Path.expand(projects), dir, since, user)

  @doc """
  The prompts of the session that Claude Code ran in folder `dir`, from `since` (Unix seconds) on
  (`ClaudeCode.Transcript.prompts/3`, conductor#94). The TechLead runs as Conductor's own user, so Conductor reads them
  itself.
  """
  defdelegate prompts(projects, dir, since), to: Transcript

  @doc "The text replies of the same session, from the same files (`ClaudeCode.Transcript.replies/3`, conductor#596)."
  defdelegate replies(projects, dir, since), to: Transcript
end
