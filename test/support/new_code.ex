defmodule ConductorWeb.NewCode do
  @moduledoc """
  Adds the new modules and the new live route of an Engineer's pull request to the app, for one test (conductor#611,
  conductor#730). The test takes them away at its end.

  It lives in the boundary of ConductorWeb, as `ConductorWeb.WorkBudget` does.
  """

  import ExUnit.Callbacks, only: [on_exit: 1]

  @doc """
  Compiles `source` as the file `name`.ex into a new folder of the code path, as `mix compile` does, so each module has
  its docs, as in the build of the app. Gives the modules.
  """
  @spec compile(String.t(), String.t()) :: [module()]
  def compile(name, source) do
    dir = Path.join(System.tmp_dir!(), "conductor-new-code-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    file = Path.join(dir, name <> ".ex")
    File.write!(file, source)
    docs = Code.get_compiler_option(:docs)
    Code.put_compiler_option(:docs, true)

    {:ok, modules, _diagnostics} =
      try do
        Kernel.ParallelCompiler.compile_to_path([file], dir, return_diagnostics: true)
      after
        Code.put_compiler_option(:docs, docs)
      end

    true = Code.prepend_path(dir)

    on_exit(fn ->
      for module <- modules, do: {:code.purge(module), :code.delete(module), :code.purge(module)}
      Code.delete_path(dir)
      File.rm_rf!(dir)
    end)

    modules
  end

  @doc """
  Recompiles the router from its source with `lines` after the route of the Controls page. The test loads the router of
  the build again at its end.
  """
  @spec add_route(String.t()) :: :ok
  def add_route(lines) do
    path = "lib/conductor_web/router.ex"
    source = File.read!(path)
    anchor = ~s|    live "/controls", ControlsLive\n|
    true = String.contains?(source, anchor)
    ignore = Code.get_compiler_option(:ignore_module_conflict)
    Code.put_compiler_option(:ignore_module_conflict, true)

    try do
      Code.compile_string(String.replace(source, anchor, anchor <> "    " <> lines <> "\n"), path)
    after
      Code.put_compiler_option(:ignore_module_conflict, ignore)
    end

    on_exit(fn ->
      :code.purge(ConductorWeb.Router)
      {:module, _router} = :code.load_file(ConductorWeb.Router)
      :code.purge(ConductorWeb.Router)
    end)
  end
end
