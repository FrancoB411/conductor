defmodule Conductor.SettingsRules do
  @moduledoc """
  The checks of the settings rules of conductor#115 (conductor#259). Each check reads the source, and names the file
  and the line of each break:

  - `env_calls/2`: only the start-up code reads or writes the OS env (guides/architecture/modules.md, section 10).
    Every other module of lib/ gets its settings from `config/`, so no setting hides in a `System.get_env` call.
  - `config_literals/2` and `lib_literals/2`: no identity has a literal value in code or config (the guides repo,
    configuration.md, "When You Add a Setting", step 3). `.env` gives each identity, and only `config/test.exs` gives
    the tests their stand-ins.
  - `config_reads/2`: Core reads no app config at run time (guides/architecture/modules.md, section 5: Core holds only
    pure functions). A read at compile time (`Application.compile_env`) stays allowed: its value is fixed in the
    compiled module.

  `env_breaks/0`, `identity_breaks/0` and `core_breaks/0` run each check on this clone. The tests of
  `test/architecture/` assert that each one is empty, and `test/features/conductor_259_test.exs` runs the Card's
  scenarios on fixtures.

  The call checks find each call as a call or a capture, by the walk of the Credo checks (`Conductor.Check.Calls`).
  They cannot see a call through a variable (`mod.get_env()`); `Conductor.Check.NoDynamicCall` fails the build on that.

  The identity check reads the syntax tree, not the text, so a comment or a doc never fails it:

  - in `config/config.exs` and `config/runtime.exs`, each key of `@keys` in a `config :conductor, <module>` call of a
    module of `@modules` whose value is a literal string or charlist, at any depth of `if` blocks;
  - in lib/, each key of `@keys` paired with a literal string in a keyword list or a map, each key of `@keys` given a
    literal default (`Keyword.get(opts, :org, "x")`, `config[:org] || "x"`), and each module attribute named by a key
    of `@keys` with a literal string (`@org "x"`). In lib/, `url` counts only for a literal with a scheme (`"http://"`),
    since `url: "/api/v1/..."` is a request option of Req.

  Its limit: it cannot see an identity under another name (`@board_org "x"`), nor one that a string builds at run
  time (`"an-" <> "org"`). The review of each pull request catches those.
  """

  # The walk of credo/checks/ is not part of the app: test/test_helper.exs loads it before the first test.
  @compile {:no_warn_undefined, Conductor.Check.Calls}

  alias Conductor.Check.Calls

  # The start-up modules, each with its reason. Keep this list and guides/architecture/modules.md, section 10, alike.
  @start_up %{
    "lib/conductor/start.ex" => "the start command reads the env that it hands to the release",
    "lib/conductor/application.ex" =>
      "the application reads RELEASE_NAME to tell a release from mix",
    "lib/mix/tasks/conductor.boot.ex" =>
      "make boot-off and make boot-on read the home and the user of the developer",
    "lib/conductor/tokens.ex" =>
      "the token hand-off reads the token that the start command handed over",
    "lib/conductor/runtime/deploy/settings.ex" =>
      "the boot loads ~/conductor/.env into the env, for config/runtime.exs"
  }

  @env_calls ~w(System.get_env System.fetch_env System.fetch_env! System.put_env)

  @config_reads ~w(Application.get_env Application.fetch_env Application.fetch_env! Application.get_all_env)

  @keys [:url, :public_url, :org, :project, :repo_base, :owner]

  @modules [
    Conductor.Adapters.GitHost.Gitea,
    Conductor.Adapters.AISession.ClaudeCode,
    Conductor.Inputs.API.Authenticator
  ]

  @configs ["config/config.exs", "config/runtime.exs"]

  @defaults [{Keyword, :get}, {Keyword, :get_lazy}, {Map, :get}, {Access, :get}]

  @doc "The start-up modules, each with its reason."
  def start_up, do: @start_up

  @doc "The identity keys that the identity check reads."
  def keys, do: @keys

  # Outside a guard, this module tests membership with Enum.member?, never `in`: CI's coverage tool
  # (cover) cannot compile an `in` on a module attribute in a body, and the coverage step crashes.

  @doc "Each read or write of the OS env in `source`, as `\"<path>:<line>: <module> calls <call>\"`."
  def env_calls(path, source), do: Calls.breaks(path, source, &Enum.member?(@env_calls, &1.call))

  @doc "Each read or write of the OS env in `files` (`{path, source}`, lib/ by default) outside the start-up modules."
  def env_breaks(files \\ files("lib/**/*.ex")) do
    for {path, source} <- files,
        path not in Map.keys(@start_up),
        found <- env_calls(path, source),
        do: found
  end

  @doc "Each run-time read of app config in `source`, as `\"<path>:<line>: <module> calls <call>\"`."
  def config_reads(path, source),
    do: Calls.breaks(path, source, &Enum.member?(@config_reads, &1.call))

  @doc "Each run-time read of app config in `files` (`{path, source}`, lib/conductor/core/ by default)."
  def core_breaks(files \\ files("lib/conductor/core/**/*.ex")) do
    for {path, source} <- files, found <- config_reads(path, source), do: found
  end

  @doc "Each literal identity in the config file `source`, as `\"<path>:<line>: <key>\"`."
  def config_literals(path, source),
    do: source |> quoted() |> collect(&config_found/1) |> format(path)

  @doc "Each literal identity in the lib/ module `source`, as `\"<path>:<line>: <key>\"`."
  def lib_literals(path, source), do: source |> quoted() |> collect(&lib_found/1) |> format(path)

  @doc """
  Each literal identity in `configs` and `libs` (`{path, source}`; by default `config/config.exs`,
  `config/runtime.exs` and lib/).
  """
  def identity_breaks(
        configs \\ Enum.map(@configs, &{&1, File.read!(&1)}),
        libs \\ files("lib/**/*.ex")
      ) do
    for({path, source} <- configs, found <- config_literals(path, source), do: found) ++
      for {path, source} <- libs, found <- lib_literals(path, source), do: found
  end

  @doc "The literal stand-in identities of `config/test.exs`."
  def stand_ins, do: config_literals("config/test.exs", File.read!("config/test.exs"))

  defp files(pattern),
    do: for(path <- Enum.sort(Path.wildcard(pattern)), do: {path, File.read!(path)})

  # The literal identities of one node of a config file, each as `{key, line}`.
  defp config_found({:config, _, [app, module, settings]}) do
    if unwrap(app) == :conductor and Enum.member?(@modules, alias_of(module)) and
         is_list(unwrap(settings)),
       do: pairs(unwrap(settings), &literal?/2),
       else: []
  end

  defp config_found(_node), do: []

  # The literal identities of one node of a module of lib/, each as `{key, line}`.
  defp lib_found(list) when is_list(list), do: pairs(list, &lib_literal?/2)
  defp lib_found({:%{}, _, fields}), do: pairs(fields, &lib_literal?/2)

  defp lib_found({:@, _, [{name, meta, [value]}]}) when name in @keys,
    do: if(lib_literal?(name, value), do: [{name, line(value, meta)}], else: [])

  defp lib_found({{:., _, [module, fun]}, meta, [_from, key, value]}),
    do: default({alias_of(module), fun}, unwrap(key), value, meta)

  defp lib_found({:||, meta, [{{:., _, [Access, :get]}, _, [_from, key]}, value]}),
    do: default({Access, :get}, unwrap(key), value, meta)

  defp lib_found(_node), do: []

  # Each literal carries its line, so a keyword pair can name it.
  defp quoted(source),
    do: Code.string_to_quoted!(source, literal_encoder: &{:ok, {:__block__, &2, [&1]}})

  defp collect(ast, found) do
    {_ast, all} = Macro.prewalk(ast, [], fn node, all -> {node, found.(node) ++ all} end)
    all
  end

  defp format(found, path),
    do:
      found
      |> Enum.uniq()
      |> Enum.sort_by(fn {key, line} -> {line, key} end)
      |> Enum.map(fn {key, line} -> "#{path}:#{line}: #{key}" end)

  defp pairs(list, literal?) do
    for {key, value} <- list,
        Enum.member?(@keys, unwrap(key)),
        literal?.(unwrap(key), value),
        do: {unwrap(key), line(value, [])}
  end

  defp default(call, key, value, meta) do
    if Enum.member?(@defaults, call) and Enum.member?(@keys, key) and lib_literal?(key, value),
      do: [{key, line(value, meta)}],
      else: []
  end

  defp lib_literal?(:url, value),
    do: literal?(:url, value) and to_string(unwrap(value)) =~ ~r{^\w+://}

  defp lib_literal?(key, value), do: literal?(key, value)

  defp literal?(_key, value) do
    case unwrap(value) do
      text when is_binary(text) -> true
      [_ | _] = chars -> List.ascii_printable?(chars)
      _other -> false
    end
  end

  # A charlist sigil (`~c"x"`) is a call of `sigil_c` with a literal string.
  defp unwrap({:__block__, _, [value]}), do: unwrap(value)

  defp unwrap({:sigil_c, _, [{:<<>>, _, [text]}, []]}) when is_binary(text),
    do: String.to_charlist(text)

  defp unwrap(value), do: value

  defp line({_, meta, _}, _default), do: Keyword.get(meta, :line)
  defp line(_value, meta), do: Keyword.get(meta, :line)

  defp alias_of({:__aliases__, _, parts}), do: Module.concat(parts)
  defp alias_of({:__block__, _, [atom]}) when is_atom(atom), do: atom
  defp alias_of(atom) when is_atom(atom), do: atom
  defp alias_of(_other), do: nil
end
