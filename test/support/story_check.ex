defmodule Conductor.StoryCheck do
  @moduledoc """
  The story check (conductor#396): each public function component that a page uses has a story under `storybook/`.

  It reads the code, not a hand-kept list. A page is the `render/1` of a module, or a template that a module embeds
  with `embed_templates` (such as `page_html/home.html.heex` and the root layout). A component counts as used when a
  page calls it, or a component that a page uses calls it. Only a call in a `~H` template or a `.heex` file counts: the
  examples of a `@doc` are text, and the stories sit outside `lib/`. A private component has no story, as a story
  calls a public function; the components that it calls still count.

  A story names its component in `def function, do: &Module.name/1`.
  """

  @lib "lib/conductor_web"
  @stories "storybook"

  # `use ConductorWeb, :html` and `:live_view` import the core components and alias the layouts (lib/conductor_web.ex).
  @use_imports [{ConductorWeb.CoreComponents, nil}]
  @use_aliases %{"Layouts" => ConductorWeb.Layouts}

  @type component :: {module(), atom()}

  @doc """
  `:ok`, or `{:error, missing}` with each used component that has no story, sorted, as `Module.name/1`.
  """
  @spec check(Path.t(), Path.t()) :: :ok | {:error, [String.t()]}
  def check(lib \\ @lib, stories \\ @stories) do
    case MapSet.difference(used(lib), storied(stories)) |> Enum.map(&label/1) |> Enum.sort() do
      [] -> :ok
      missing -> {:error, missing}
    end
  end

  @doc "The public function components that the pages under `lib` use."
  @spec used(Path.t()) :: MapSet.t(component())
  def used(lib \\ @lib) do
    defs = definitions(lib)
    roots = for {key, %{page?: true}} <- defs, do: key

    defs
    |> reach(roots, MapSet.new(roots))
    |> Enum.filter(&(not defs[&1].page? and defs[&1].public?))
    |> MapSet.new()
  end

  @doc "The components that the stories under `stories` show."
  @spec storied(Path.t()) :: MapSet.t(component())
  def storied(stories \\ @stories) do
    for file <- Path.wildcard(Path.join(stories, "**/*.story.exs")),
        [module, name] <-
          Regex.scan(~r/def function,\s*do:\s*&([\w.]+)\.(\w+)\/1/, File.read!(file),
            capture: :all_but_first
          ),
        into: MapSet.new(),
        do: {Module.concat([module]), String.to_atom(name)}
  end

  @doc "A component as a reader names it: `ConductorWeb.ScreenComponents.lane/1`."
  @spec label(component()) :: String.t()
  def label({module, name}), do: "#{inspect(module)}.#{name}/1"

  defp reach(_defs, [], seen), do: seen

  defp reach(defs, [key | rest], seen) do
    next = Enum.reject(defs[key].calls, &MapSet.member?(seen, &1))
    reach(defs, next ++ rest, Enum.into(next, seen))
  end

  # Each function that renders HEEx, as {module, name} => %{page?, public?, calls}, with its calls resolved to the
  # components of `lib`. A call to a component of another library, such as `<.link>`, drops out.
  defp definitions(lib) do
    modules = Enum.flat_map(Path.wildcard(Path.join(lib, "**/*.ex")), &modules/1)
    known = for m <- modules, f <- m.functions, into: MapSet.new(), do: {m.module, f.name}
    names = MapSet.new(modules, & &1.module)

    for m <- modules, f <- m.functions, into: %{}, do: entry(f, m, known, names)
  end

  defp entry(function, m, known, names) do
    calls =
      function.heex
      |> calls()
      |> Enum.map(&resolve(&1, m, known, names))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    {{m.module, function.name}, Map.put(Map.take(function, [:page?, :public?]), :calls, calls)}
  end

  defp modules(file) do
    file
    |> File.read!()
    |> Code.string_to_quoted!()
    |> collect_modules(Path.dirname(file))
  end

  defp collect_modules(ast, dir) do
    {_, found} =
      Macro.prewalk(ast, [], fn
        {:defmodule, _, [{:__aliases__, _, parts}, [do: body]]} = node, acc ->
          {node, [module_info(Module.concat(parts), body, dir) | acc]}

        node, acc ->
          {node, acc}
      end)

    found
  end

  defp module_info(module, body, dir) do
    forms = block(body)
    uses_web? = Enum.any?(forms, &match?({:use, _, [{:__aliases__, _, [:ConductorWeb]} | _]}, &1))

    %{
      module: module,
      imports: imports(forms) ++ if(uses_web?, do: @use_imports, else: []),
      aliases: Map.merge(if(uses_web?, do: @use_aliases, else: %{}), aliases(forms)),
      functions: functions(forms) ++ templates(forms, dir)
    }
  end

  defp block({:__block__, _, forms}), do: forms
  defp block(form), do: [form]

  defp imports(forms) do
    for {:import, _, [{:__aliases__, _, parts} | opts]} <- forms do
      only = opts |> List.first([]) |> Keyword.get(:only)
      {Module.concat(parts), only && Keyword.keys(only)}
    end
  end

  defp aliases(forms) do
    for {:alias, _, [{:__aliases__, _, parts} | _]} <- forms,
        into: %{},
        do: {parts |> List.last() |> Atom.to_string(), Module.concat(parts)}
  end

  # The functions of one argument that render HEEx: `render/1` is a page, any other a component.
  defp functions(forms) do
    for {kind, _, [head, [do: body]]} when kind in [:def, :defp] <- forms,
        {name, [_arg]} <- [name_and_args(head)],
        heex = sigils(body),
        heex != [] do
      %{name: name, public?: kind == :def, page?: name == :render, heex: Enum.join(heex, "\n")}
    end
  end

  defp name_and_args({:when, _, [head | _]}), do: name_and_args(head)
  defp name_and_args({name, _, args}) when is_atom(name) and is_list(args), do: {name, args}
  defp name_and_args(_), do: {nil, []}

  defp sigils(ast) do
    {_, found} =
      Macro.prewalk(ast, [], fn
        {:sigil_H, _, [{:<<>>, _, [text]}, _]} = node, acc when is_binary(text) ->
          {node, [text | acc]}

        node, acc ->
          {node, acc}
      end)

    found
  end

  # `embed_templates "page_html/*"`: each template is a page, a function named by its file.
  defp templates(forms, dir) do
    for {:embed_templates, _, [pattern | _]} <- forms,
        file <- Path.wildcard(Path.join(dir, pattern <> ".heex")) do
      name = file |> Path.basename() |> String.split(".") |> hd() |> String.to_atom()
      %{name: name, public?: true, page?: true, heex: File.read!(file)}
    end
  end

  # The component calls of a template, `<.name` and `<Alias.name`, outside its HEEx comments.
  defp calls(heex) do
    text = String.replace(heex, ~r/<%!--.*?--%>/s, "")

    local =
      for [name] <- Regex.scan(~r/<\.([a-z_]\w*)/, text, capture: :all_but_first),
          do: {:local, name}

    remote =
      for [mod, name] <-
            Regex.scan(~r/<([A-Z][\w.]*)\.([a-z_]\w*)/, text, capture: :all_but_first),
          do: {:remote, mod, name}

    local ++ remote
  end

  # A local call is a component of the module itself, or of a module it imports.
  defp resolve({:local, name}, m, known, _names) do
    with {:ok, atom} <- existing_atom(name) do
      [{m.module, nil} | m.imports]
      |> Enum.find(fn {module, only} -> imported?(atom, only) and {module, atom} in known end)
      |> case do
        {module, _only} -> {module, atom}
        nil -> nil
      end
    end
  end

  defp resolve({:remote, mod, name}, m, known, names) do
    module =
      Map.get(m.aliases, mod) ||
        Enum.find(names, &(inspect(&1) == mod or String.ends_with?(inspect(&1), "." <> mod)))

    with {:ok, atom} <- existing_atom(name),
         true <- MapSet.member?(known, {module, atom}) do
      {module, atom}
    else
      _ -> nil
    end
  end

  defp imported?(_atom, nil), do: true
  defp imported?(atom, only), do: atom in only

  defp existing_atom(name) do
    {:ok, String.to_existing_atom(name)}
  rescue
    ArgumentError -> nil
  end
end
