defmodule ConductorWeb.WorkBudget do
  @moduledoc """
  Counts the work of each Query and of each page load, in reductions of the Erlang VM, never in time (conductor#611).
  A time limit fails on a busy CI runner, not on slow code. A reduction count gives the same answer on a busy runner.

  The targets come from the code, so a new Query or a new page falls under the budget with no edit:

  - `queries/1` lists each public function of each module under `Conductor.Inputs.API.Queries`. Each one takes the
    Scope first (`Conductor.Check.ScopeFirst`).
  - `ConductorWeb.DisplayLoads.page_routes/0` lists the live routes of Conductor's pages.

  A big target declares its own budget beside its code, with its count at master and its reason in a comment: a Query
  in the metadata of its function's docs, `@doc work_budget: <reductions>`, and a page in the metadata of its
  LiveView's moduledoc, `@moduledoc work_budget: <reductions>`. Every other target has the default budget of its kind.

  `query_works/4` calls each Query once and sums the reductions of the caller and of the StateKeeper. `page_works/2`
  loads each page once and sums the reductions of the caller, of the page's process, of each task of its background
  load and of the StateKeeper, from `live/2` to the end of the load. The work of the caller holds one render of the
  ended page, and no render while the test waits (conductor#730). Each one calls its target once before it counts, so
  the count includes no first load of code. It also collects the garbage of the caller and of the StateKeeper before it
  counts, so the count includes no collection of older data (conductor#596). `over/1` names each target over its budget,
  with its count.

  It lives in the boundary of ConductorWeb, as `ConductorWeb.DisplayLoads` does. It calls each Query with `apply/3`.
  """

  import ConductorWeb.DisplayLoads, only: [loaded: 1]
  import Phoenix.ConnTest, only: [build_conn: 0, get: 2]
  import Phoenix.LiveViewTest, only: [live: 2]

  alias Conductor.Runtime.StateKeeper

  @endpoint ConductorWeb.Endpoint

  @queries "Elixir.Conductor.Inputs.API.Queries."

  # The default budgets: about 1.5 times the highest count at master on 2026-12-20, of the targets with no budget of
  # their own. The page counts fell on 2026-12-23, and their budget stayed (conductor#730). So a target that doubles its
  # work fails. A count varies by about 3% from one run to the next.
  # The counts at master, in reductions:
  # - Queries: 9,319 for the lanes, the highest (conductor#697); 9,223 for the roadmap graph; 5,008 for the Action log
  #   of a Card; under 3,200 for the others.
  # - Pages: 32,555 for the start page, the highest; 30,054 for the Controls page (conductor#730).
  @default %{query: 14_000, page: 62_000}

  @doc "The default budget of a Query (`:query`) or of a page load (`:page`), in reductions."
  @spec default(:query | :page) :: pos_integer()
  def default(kind), do: Map.fetch!(@default, kind)

  @typedoc """
  The work of one target: its name, its count of reductions, its budget, and for a page the count of its background
  loads.
  """
  @type work :: %{
          target: String.t(),
          count: non_neg_integer(),
          budget: pos_integer(),
          loads: non_neg_integer()
        }

  @doc """
  Each Query of `modules`, such as `Application.spec(:conductor, :modules)`: each public function of each module under
  `Conductor.Inputs.API.Queries`, as `{module, function, arity}`.
  """
  @spec queries([module()]) :: [mfa()]
  def queries(modules) do
    for module <- Enum.sort(modules),
        String.starts_with?(Atom.to_string(module), @queries),
        {function, arity} <- module.__info__(:functions),
        # A Query takes the Scope first. Mimic adds `__mimic_info__/0` to each module that a test replaces.
        arity >= 1,
        do: {module, function, arity}
  end

  @doc """
  The work of one call of each Query of `modules` with `scope`. The other arguments come from `values`, by their names
  in the Query's docs (`args/3`). A Query with no budget of its own has `default`.
  """
  @spec query_works([module()], Conductor.Scope.t(), %{String.t() => term()}, pos_integer()) ::
          [work()]
  def query_works(modules, scope, values, default) do
    for mfa <- queries(modules) do
      args = args(mfa, scope, values)
      _warm = count(fn -> call(mfa, args) end)
      {count, 0} = count(fn -> call(mfa, args) end)
      %{target: name(mfa), count: count, budget: budget(mfa, default), loads: 0}
    end
  end

  @doc """
  The arguments of the Query `mfa`: `scope` first, then the value of each other argument by its name in the function's
  docs, such as `card` or `period`. An argument with no value in `values` raises, and names the Query and the argument.
  """
  @spec args(mfa(), Conductor.Scope.t(), %{String.t() => term()}) :: [term()]
  def args({_module, _function, 1}, scope, _values), do: [scope]

  def args(mfa, scope, values) do
    rest =
      for name <- mfa |> arg_names() |> Enum.drop(1) do
        case Map.fetch(values, name) do
          {:ok, value} ->
            value

          :error ->
            raise "The work budget test has no value for the argument `#{name}` of #{name(mfa)}. " <>
                    "Add one to its values of arguments."
        end
      end

    [scope | rest]
  end

  # The names of the arguments of `mfa`, from the signature in its docs, such as "measures(scope, period)".
  defp arg_names({module, function, arity}) do
    {:docs_v1, _, _, _, _, _, docs} = Code.fetch_docs(module)

    [signature] =
      for {{:function, ^function, ^arity}, _, [signature], _, _} <- docs, do: signature

    [_all, inside] = Regex.run(~r/\((.*)\)/, signature)

    inside
    |> String.split(",")
    |> Enum.map(&(&1 |> String.split("\\\\") |> hd() |> String.trim()))
  end

  defp call({module, function, _arity}, args) do
    _result = apply(module, function, args)
    0
  end

  @doc """
  The work of one load of each page at `paths`, from `live/2` to the end of its background load. A page with no budget
  of its own has `default`. A task of a load sends its own count at the end of its telemetry span
  (`ConductorWeb.LoadInBackground`).
  """
  @spec page_works([String.t()], pos_integer()) :: [work()]
  def page_works(paths, default) do
    test = self()
    id = {__MODULE__, make_ref()}

    :ok =
      :telemetry.attach(
        id,
        [:conductor, :page, :load, :stop],
        fn _event, _measurements, _meta, _config ->
          send(test, {:load_reductions, reductions(self())})
        end,
        nil
      )

    try do
      for path <- paths do
        _warm = count(fn -> load(path) end)
        {count, loads} = count(fn -> load(path) end)
        %{target: path, count: count, budget: budget(path, default), loads: loads}
      end
    after
      :telemetry.detach(id)
    end
  end

  # Loads the page at `path`, and gives the reductions of its process.
  defp load(path) do
    {:ok, view, _html} = live(build_conn(), path)
    _html = loaded(view)
    reductions(view.pid)
  end

  # The reductions of the caller and of the StateKeeper during `work`, plus the reductions that `work` gives, plus those
  # of each task of a load that ended in it; and the count of those tasks.
  defp count(work) do
    keeper = Process.whereis(StateKeeper)
    Enum.each([self(), keeper], &collect/1)
    before = reductions(self()) + reductions(keeper)
    more = work.()
    {tasks, loads} = load_reductions(0, 0)
    {reductions(self()) + reductions(keeper) - before + more + tasks, loads}
  end

  # The VM counts a garbage collection as reductions of the process, and it chooses the moment by the data of earlier
  # calls. With the big heap of the StateKeeper, the VM added up to 24,000 reductions for one collection to a Query of
  # 9,200. In the full collection, the VM drops the old data. In the minor one, the VM moves the kept data out of the
  # reach of the next minor one.
  defp collect(nil), do: :ok

  defp collect(pid) do
    :erlang.garbage_collect(pid)
    :erlang.garbage_collect(pid, type: :minor)
  end

  defp load_reductions(sum, loads) do
    receive do
      {:load_reductions, count} -> load_reductions(sum + count, loads + 1)
    after
      0 -> {sum, loads}
    end
  end

  @doc """
  The budget of the Query `{module, function, arity}`, or of the page at the path `path`: its own budget in the metadata
  of its docs, or `default`.
  """
  @spec budget(mfa() | String.t(), pos_integer()) :: pos_integer()
  def budget({module, function, arity}, default) do
    {:docs_v1, _, _, _, _, _, docs} = Code.fetch_docs(module)

    Enum.find_value(docs, default, fn
      {{:function, ^function, ^arity}, _, _, _, meta} -> Map.get(meta, :work_budget, default)
      _other -> nil
    end)
  end

  def budget(path, default) when is_binary(path) do
    %{phoenix_live_view: {view, _, _, _}} =
      Phoenix.Router.route_info(ConductorWeb.Router, "GET", path, "localhost")

    {:docs_v1, _, _, _, _, meta, _docs} = Code.fetch_docs(view)
    Map.get(meta, :work_budget, default)
  end

  @doc "Each work of `works` over its budget, as a line that names its target, its count and its budget."
  @spec over([work()]) :: [String.t()]
  def over(works) do
    for %{target: target, count: count, budget: budget} <- works,
        count > budget,
        do: "#{target} did #{count} reductions, over its budget of #{budget}"
  end

  @doc "The name of the Query `mfa`, such as `Conductor.Inputs.API.Queries.ToDo.run/1`."
  @spec name(mfa()) :: String.t()
  def name({module, function, arity}), do: "#{inspect(module)}.#{function}/#{arity}"

  defp reductions(nil), do: 0

  defp reductions(pid) do
    case Process.info(pid, :reductions) do
      {:reductions, count} -> count
      nil -> 0
    end
  end
end
