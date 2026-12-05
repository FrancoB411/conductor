defmodule Conductor.Architecture.NoIdentityLiteralTest do
  @moduledoc """
  No identity has a literal value in code or config (dendral/guides configuration.md, "When You Add a Setting", step
  3; conductor#115, conductor#259). The identities are the Git host URL, its organization, its project, the Engineer
  repo base and the Owner: `.env` gives each one, and only `config/test.exs` gives the tests their stand-ins. The
  failure names the file, the line and the setting of each literal.

  The scan reads the syntax tree, not the text, so a comment or a doc never fails it:

  - in `config/config.exs` and `config/runtime.exs`, each key of `@keys` in a `config :conductor, <module>` call of a
    module of `@modules` whose value is a literal string or charlist, at any depth of `if` blocks;
  - in lib/, each key of `@keys` paired with a literal string in a keyword list or a map, each key of `@keys` given a
    literal default (`Keyword.get(opts, :org, "x")`, `config[:org] || "x"`), and each module attribute named by a key
    of `@keys` with a literal string (`@org "x"`). In lib/, `url` counts only for a literal with a scheme (`"http://"`),
    since `url: "/api/v1/..."` is a request option of Req.

  Its limit: it cannot see an identity under another name (`@board_org "x"`), nor one that a string builds at run
  time (`"dend" <> "ral"`). The review of each pull request catches those.
  """

  use ExUnit.Case, async: true

  @keys [:url, :org, :project, :repo_base, :owner]

  @modules [
    Conductor.Adapters.GitHost.Gitea,
    Conductor.Adapters.Engineer.ClaudeCode,
    Conductor.Inputs.API.Authenticator
  ]

  @configs ["config/config.exs", "config/runtime.exs"]

  @defaults [{Keyword, :get}, {Keyword, :get_lazy}, {Map, :get}, {Access, :get}]

  @doc "Each literal identity in the config file `source`, as `\"<path>:<line>: <key>\"`."
  def config_literals(path, source),
    do: source |> quoted() |> collect(&config_found/1) |> format(path)

  @doc "Each literal identity in the lib/ module `source`, as `\"<path>:<line>: <key>\"`."
  def lib_literals(path, source), do: source |> quoted() |> collect(&lib_found/1) |> format(path)

  # The literal identities of one node of a config file, each as `{key, line}`.
  defp config_found({:config, _, [app, module, settings]}) do
    if unwrap(app) == :conductor and alias_of(module) in @modules and is_list(unwrap(settings)),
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

  test "config/config.exs and config/runtime.exs give no identity a literal value" do
    breaks = for path <- @configs, found <- config_literals(path, File.read!(path)), do: found

    assert breaks == [],
           "An identity has no value in code (dendral/guides configuration.md). Read it from .env in " <>
             "config/runtime.exs, and give the tests their stand-in in config/test.exs:\n" <>
             Enum.join(breaks, "\n")
  end

  test "no module of lib/ gives an identity a literal value" do
    breaks =
      for path <- Enum.sort(Path.wildcard("lib/**/*.ex")),
          found <- lib_literals(path, File.read!(path)),
          do: found

    assert breaks == [],
           "An identity has no value in code (dendral/guides configuration.md). Read it from config/ instead:\n" <>
             Enum.join(breaks, "\n")
  end

  test "the test stand-ins of config/test.exs are literals, and stay in the tests" do
    stand_ins = config_literals("config/test.exs", File.read!("config/test.exs"))

    for key <- @keys,
        do:
          assert(
            Enum.any?(stand_ins, &String.ends_with?(&1, ": #{key}")),
            "no stand-in for #{key}"
          )
  end

  test "a fixture config with a literal org fails and names the line, and a read of .env passes" do
    source = """
    import Config
    # org: "in a comment"
    config :conductor, Conductor.Adapters.GitHost.Gitea,
      read_token: System.get_env("GITEA_TOKEN"),
      org: "an-org"

    if config_env() == :prod do
      config :conductor, Conductor.Adapters.Engineer.ClaudeCode, repo_base: ~c"ssh://git@host/org"
      config :conductor, Conductor.Inputs.API.Authenticator, owner: System.fetch_env!("CONDUCTOR_OWNER")
      config :conductor, ConductorWeb.Endpoint, url: [host: "localhost"]
    end
    """

    assert config_literals("config/config.exs", source) == [
             "config/config.exs:5: org",
             "config/config.exs:8: repo_base"
           ]
  end

  test "a fixture module with a literal identity fails and names the line and the setting" do
    source = ~S'''
    defmodule Conductor.Adapters.Fixture do
      @moduledoc "owner: \"in a doc\""
      @org "an-org"
      def a(opts), do: Keyword.get(opts, :owner, "an-owner")
      def b(config), do: config[:project] || "Conductor"
      def c, do: %{repo_base: "ssh://git@host/org"}
      def d, do: [url: "http://127.0.0.1:3000"]
      def e(org), do: Req.post!(url: "/api/v1/orgs/#{org}", headers: [])
      def f, do: [url: "/api/v1/version", org: setting(:org)]
    end
    '''

    assert lib_literals("lib/fixture.ex", source) == [
             "lib/fixture.ex:3: org",
             "lib/fixture.ex:4: owner",
             "lib/fixture.ex:5: project",
             "lib/fixture.ex:6: repo_base",
             "lib/fixture.ex:7: url"
           ]
  end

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
        unwrap(key) in @keys,
        literal?.(unwrap(key), value),
        do: {unwrap(key), line(value, [])}
  end

  defp default(call, key, value, meta) do
    if call in @defaults and key in @keys and lib_literal?(key, value),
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
