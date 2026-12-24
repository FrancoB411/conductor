defmodule ConductorWeb.DisplayLoads do
  @moduledoc """
  Waits for the load of a Display, and counts its loads (conductor#603). The Progress page and the Controls page load
  their snapshot in a task of LiveView's `start_async/3`, one load at a time, so a test that reads the page after
  `live/2` or after an Event waits with `loaded/1` first.

  `count_calls/1` and `started/1` count the calls of the load function in the tasks of the loads: an Erlang call trace
  on that one function, so the pages keep no counter for the tests.

  `event_clauses/1` reads the source of a page, so a test checks that each Event of the page goes through
  `ConductorWeb.LoadInBackground.load_in_background/2` and reads nothing in the page's process.
  """

  import Phoenix.LiveViewTest, only: [element: 2, render: 1, render_hook: 3]

  alias Phoenix.LiveView.Channel

  # The longest wait for one load: a load reads the StateKeeper five times in a row.
  @wait 5_000

  @doc """
  Waits until `view` runs no load: each load that runs, the one more load that an Event during it starts, and each
  graph drawing after it. Gives the page as `render/1` draws it then.

  It renders the page once, at the end. A render of the Progress page costs up to 540,000 reductions of the caller, so
  a render in each round of the wait made the work budget count depend on the speed of the machine (conductor#730).
  """
  @spec loaded(Phoenix.LiveViewTest.View.t()) :: String.t()
  def loaded(view) do
    :ok = wait(view.pid)
    render(view)
  end

  # The ping is a call to the page's process, so the page has handled the end of a task before the next check.
  defp wait(page) do
    :ok = Channel.ping(page)

    case Channel.async_pids(page) do
      {:ok, []} ->
        :ok

      {:ok, tasks} ->
        Enum.each(tasks, &ended/1)
        wait(page)
    end
  end

  defp ended(task) do
    ref = Process.monitor(task)

    receive do
      {:DOWN, ^ref, :process, ^task, _reason} -> :ok
    after
      @wait -> raise "a background task of the page ran for more than #{@wait} ms"
    end
  end

  @doc """
  Opens the milestone drawer `id` of the Progress page as the browser does, and waits for its graph (conductor#603).
  The hook `ProgressMotion` sends `draw_graph` when a drawer opens, by a press or by the tray's link; a LiveView test
  runs no script, so it sends the event itself.
  """
  @spec open_drawer(Phoenix.LiveViewTest.View.t(), String.t()) :: String.t()
  def open_drawer(view, id) do
    _html = render_hook(view, "draw_graph", %{"id" => id})
    loaded(view)
  end

  @doc "The value and the unit that the tile of the measure `name` shows in the Performance tray, such as `4min`."
  @spec shown(Phoenix.LiveViewTest.View.t(), String.t()) :: String.t()
  def shown(view, name) do
    view
    |> element("#measure-#{name}-value")
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.text()
    |> String.split()
    |> Enum.join(" ")
  end

  @doc "Whether `view` runs a load now."
  @spec loading?(Phoenix.LiveViewTest.View.t()) :: boolean()
  def loading?(view), do: Channel.async_pids(view.pid) != {:ok, []}

  @doc """
  The paths of the live routes of Conductor's pages, with no parameter (conductor#603). The Storybook routes show the
  parts, not a page of Conductor, so they are not in it.
  """
  @spec page_routes() :: [String.t()]
  def page_routes,
    do:
      for(
        %{
          plug: Phoenix.LiveView.Plug,
          path: path,
          metadata: %{phoenix_live_view: {module, _, _, _}}
        } <-
          ConductorWeb.Router.__routes__(),
        module |> inspect() |> String.starts_with?("ConductorWeb."),
        not String.contains?(path, [":", "*"]),
        do: path
      )

  @doc """
  Counts from now on the calls of `{module, function, arity}`, such as `ConductorWeb.Progress.load/1`, in each process
  that starts after this call, such as the task of a load. The trace ends with the test. `started/1` gives the count.
  """
  @spec count_calls(mfa()) :: :ok
  def count_calls(mfa) do
    1 = :erlang.trace_pattern(mfa, true, [:global])
    _count = :erlang.trace(:new_processes, true, [:call, {:tracer, self()}])

    ExUnit.Callbacks.on_exit(fn ->
      _count = :erlang.trace(:new_processes, false, [:call])
      _off = :erlang.trace_pattern(mfa, false, [:global])
    end)

    :ok
  end

  @doc """
  The count of the calls of `mfa` that started since `count_calls/1` or since the last `started/1`. A call sends its
  trace message when it starts, so a load that still waits on the StateKeeper counts too.
  """
  @spec started(mfa()) :: non_neg_integer()
  def started(mfa), do: count(mfa, 0)

  defp count({module, function, _arity} = mfa, count) do
    receive do
      {:trace, _pid, :call, {^module, ^function, _args}} -> count(mfa, count + 1)
    after
      0 -> count
    end
  end

  # The last part of the alias of each module whose call reads the StateKeeper, and `Progress.load/1`, the load of the
  # Progress page.
  @readers ~w(Controls Lanes Roadmap ToDo Performance StateKeeper)

  @doc """
  Each `handle_info({:event, _}, socket)` clause of the page in the file `path`: its line, whether it reaches
  `load_in_background/2`, and each read that it makes in the page's process. It follows each local call, and skips the
  body of each `fn`, which the task of the load runs.
  """
  @spec event_clauses(Path.t()) :: [
          %{line: pos_integer(), background?: boolean(), reads: [String.t()]}
        ]
  def event_clauses(path) do
    {:ok, ast} = path |> File.read!() |> Code.string_to_quoted()
    defs = defs(ast)

    for {line, body} <- Map.get(defs, :handle_info, []), event?(body) do
      {background?, reads} = walk(elem(body, 1), defs, MapSet.new())
      %{line: line, background?: background?, reads: reads}
    end
  end

  # The clauses of each `def` and `defp` of the file, by name: `{line, {args, body}}`.
  defp defs(ast) do
    {_ast, defs} =
      Macro.prewalk(ast, %{}, fn
        {kind, meta, [head, [do: body]]} = node, acc when kind in [:def, :defp] ->
          {name, args} = name_args(head)

          {node,
           Map.update(
             acc,
             name,
             [{meta[:line], {args, body}}],
             &[{meta[:line], {args, body}} | &1]
           )}

        node, acc ->
          {node, acc}
      end)

    defs
  end

  defp name_args({:when, _meta, [head, _guard]}), do: name_args(head)
  defp name_args({name, _meta, args}), do: {name, args || []}

  defp event?({[{:event, _event} | _args], _body}), do: true
  defp event?(_clause), do: false

  # Whether `body` reaches `load_in_background`, and the reads it makes, through each local call it makes.
  defp walk(body, defs, seen) do
    {_ast, {background?, reads, _seen}} =
      Macro.prewalk(body, {false, [], seen}, &step(&1, &2, defs))

    {background?, Enum.uniq(reads)}
  end

  # The task of a load runs the body of a `fn`, not the page's process.
  defp step({:fn, _meta, _clauses}, acc, _defs), do: {nil, acc}

  defp step({:load_in_background, _meta, args} = node, {_background?, reads, seen}, _defs)
       when is_list(args),
       do: {node, {true, reads, seen}}

  defp step({{:., _meta, [{:__aliases__, _, parts}, fun]}, _, _args} = node, acc, _defs) do
    {background?, reads, seen} = acc
    {node, {background?, read(parts, fun) ++ reads, seen}}
  end

  defp step({name, _meta, args} = node, acc, defs) when is_atom(name) and is_list(args),
    do: {node, local(name, acc, defs)}

  defp step(node, acc, _defs), do: {node, acc}

  # A call of a local function of the page: the walk follows each of its clauses once.
  defp local(name, {background?, reads, seen} = acc, defs) do
    if is_map_key(defs, name) and name not in seen do
      {more?, more, seen} = walk_all(defs[name], defs, MapSet.put(seen, name))
      {background? or more?, more ++ reads, seen}
    else
      acc
    end
  end

  defp walk_all(clauses, defs, seen) do
    Enum.reduce(clauses, {false, [], seen}, fn {_line, {_args, body}},
                                               {background?, reads, seen} ->
      {more?, more} = walk(body, defs, seen)
      {background? or more?, more ++ reads, seen}
    end)
  end

  defp read(parts, fun) do
    parts = Enum.map(parts, &Atom.to_string/1)
    name = List.last(parts)

    if reader?(name, fun, parts), do: ["#{Enum.join(parts, ".")}.#{fun}"], else: []
  end

  defp reader?("Progress", :load, _parts), do: true
  defp reader?(name, _fun, parts), do: name in @readers or "Queries" in parts
end
