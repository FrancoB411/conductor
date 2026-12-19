defmodule Conductor.GapScan.Timers do
  @moduledoc """
  The timer scan (guides/architecture/loop-and-state.md, section 6; conductor#209). It lists each timer of lib/ by
  its timer key: the module, the function that holds it, the call and the message, and holds the kind of each in
  `entries/0`. A timer with no entry fails `test/architecture/timers_scan_test.exs`, and so does an entry with no
  timer: the Card that moves a timer deletes its entry.

  A timer is a call of `Process.send_after`, `Process.sleep`, `:timer`, `:erlang.send_after`,
  `:erlang.start_timer` or `Task.yield`, or a `receive` with an `after`. The kinds are the rows of the table of
  section 6: `:due_time`, `:poll_loop`, `:display_refresh`, `:wait_in_action`, and `{:kept, reason}`. The scan
  finds each call by the walk of the Credo checks (`Conductor.Check.Calls`, which test/test_helper.exs loads).
  """

  # The walk of credo/checks/ is not part of the app: test/test_helper.exs loads it before the first test.
  @compile {:no_warn_undefined, Conductor.Check.Calls}

  alias Conductor.Check.Calls

  @type key ::
          {module :: String.t() | nil, function :: String.t() | nil, call :: String.t(),
           message :: String.t() | nil}
  @type kind ::
          :due_time
          | :poll_loop
          | :display_refresh
          | :wait_in_action
          | {:kept, reason :: String.t()}

  @entries %{
    # The pause between the commands that start an Engineer's session, inside the one start.
    {"Conductor.Adapters.AISession.ClaudeCode.Programs", "run_all/2", "Process.sleep", nil} =>
      :wait_in_action,
    # A wait for the Engineer's session, with a time limit; it runs on its own copy of Poller.wait_until/2.
    {"Conductor.Adapters.AISession.ClaudeCode.Programs", "wait_until/3", "Process.sleep", nil} =>
      :wait_in_action,
    # The pause between two sends of a branch update after a 5xx of Gitea, at most 3 sends, inside the one update
    # (conductor#429, conductor#495).
    {"Conductor.Adapters.GitHost.Gitea", "updated/5", ":timer.sleep", nil} => :wait_in_action,
    # The one shared wait function, Poller.wait_until/2.
    {"Conductor.Runtime.Poller", "tries/3", "Process.sleep", nil} => :wait_in_action,
    # The settle of the login watch (conductor#564): a file event starts it, and it joins the events of one write of
    # the login into one copy. No clock starts a copy.
    {"Conductor.Runtime.LoginWatch", "handle_info/2", "Process.send_after", ":copy"} =>
      {:kept, "it joins the inotify events of one write of the Claude login into one copy"},
    # make start waits for the old Conductor to stop, with a time limit, on its own loop, not Poller.wait_until/2.
    {"Conductor.Start", "wait/3", "Process.sleep", nil} => :wait_in_action,
    # make start waits for the start page to answer, with a time limit, before it opens the browser (conductor#363).
    {"Conductor.Start.Browser", "wait/3", "Process.sleep", nil} => :wait_in_action,
    # The time limit of the GitHost read of the style guide, inside the answer of the TechLead's SessionStart hook
    # (conductor#310).
    {"Conductor.Inputs.SessionStart", "guide/0", "Task.yield", nil} => :wait_in_action,
    # The time limit of the GitHost reads of the files of a Checked line, inside the answer of the Stop hook
    # (conductor#310).
    {"Conductor.Inputs.OutputScan", "files/1", "Task.yield_many", nil} => :wait_in_action,
    # The time limit of the GitHost reads of the CI logs, inside the answer of the query ci_log (conductor#341).
    {"Conductor.Inputs.Sensors.CILog", "read/1", "Task.yield", nil} => :wait_in_action
  }

  @doc "The kind of each timer of lib/, by its timer key."
  @spec entries() :: %{key() => kind()}
  def entries, do: @entries

  @doc "Each timer of `sources`, a list of `{path, text}`, with its key, its file and its line, in order of file."
  @spec timers([{Path.t(), String.t()}]) :: [%{key: key(), path: Path.t(), line: pos_integer()}]
  def timers(sources) do
    for {path, text} <- sources,
        %{module: module, function: function, call: call, args: args, line: line} <-
          Calls.calls(Code.string_to_quoted!(text)),
        timer = timer(call, args),
        do: %{key: {module, function, elem(timer, 0), elem(timer, 1)}, path: path, line: line}
  end

  @doc """
  `:ok`, or `{:error, message}` when a timer of `sources` has no entry in `entries`, or an entry has no timer. The
  message names the module, the function, the call and the line of each timer with no entry.
  """
  @spec check([{Path.t(), String.t()}], %{key() => kind()}) :: :ok | {:error, String.t()}
  def check(sources \\ lib_sources(), entries \\ @entries) do
    timers = timers(sources)

    case unlisted(timers, entries) ++ stale(timers, entries) do
      [] ->
        :ok

      breaks ->
        {:error,
         "Each timer of lib/ has one entry in test/support/gap_scan/timers.ex, with its kind " <>
           "(guides/architecture/loop-and-state.md, section 6).\n" <> Enum.join(breaks, "\n")}
    end
  end

  defp unlisted(timers, entries),
    do:
      for(
        timer <- timers,
        not Map.has_key?(entries, timer.key),
        do: "Timer with no entry: " <> name(timer)
      )

  defp stale(timers, entries) do
    keys = MapSet.new(timers, & &1.key)
    for {key, _kind} <- entries, key not in keys, do: "Entry with no timer: " <> inspect(key)
  end

  defp name(%{key: {module, function, call, message}, path: path, line: line}) do
    "#{path}:#{line}: #{module || "a module"}, #{function || "no function"}: #{call}" <>
      if(message, do: " with #{message}", else: "")
  end

  @doc "Each source file of lib/, as `{path, text}`."
  def lib_sources,
    do: for(path <- Enum.sort(Path.wildcard("lib/**/*.ex")), do: {path, File.read!(path)})

  # The call and the message of a timer, or nil for a call that is no timer.
  defp timer("Process.send_after" = call, [_dest, message | _]), do: {call, text(message)}
  defp timer(":erlang.send_after" = call, [_time, _dest, message | _]), do: {call, text(message)}
  defp timer(":erlang.start_timer" = call, [_time, _dest, message | _]), do: {call, text(message)}
  defp timer(":timer.send_after" = call, [_time | rest]), do: {call, text(List.last(rest))}
  defp timer(":timer.send_interval" = call, [_time | rest]), do: {call, text(List.last(rest))}

  defp timer(":timer.apply_after" = call, [_time | rest]),
    do: {call, Enum.map_join(rest, ", ", &text/1)}

  defp timer(":timer.apply_interval" = call, [_time | rest]),
    do: {call, Enum.map_join(rest, ", ", &text/1)}

  defp timer(call, _args) when call in ~w(Process.sleep :timer.sleep Task.yield Task.yield_many),
    do: {call, nil}

  defp timer("receive", [clauses]) when is_list(clauses),
    do: if(Keyword.has_key?(clauses, :after), do: {"receive after", nil})

  defp timer(_call, _args), do: nil

  defp text(nil), do: nil
  defp text(ast), do: Macro.to_string(ast)
end
