defmodule ProdSettings do
  @moduledoc """
  Checks .env.example against the code (dendral/Dendral-Platform#415, conductor#115).
  Unit tests never load config/runtime.exs the way a release does, so a setting
  production lacks shows only after a deploy; these checks show it in CI.
  """

  @doc """
  The listed names, each with its marks (`:compose`, `:coolify`). A name is the start of a line, before `=` or a space,
  or after `# ` and before `=`: an optional setting that .env.example lists commented out. Any other comment is no name.
  """
  def names(path) do
    for line <- File.read!(path) |> String.split("\n"),
        [_, name] <- [Regex.run(~r/^(?:#\s*)?([A-Z][A-Z0-9_]*)=/, line) || plain(line)] do
      marks = for mark <- ~w(compose coolify), line =~ ~r/#\s*#{mark}\b/, do: String.to_atom(mark)
      {name, marks}
    end
  end

  defp plain(line), do: Regex.run(~r/^([A-Z][A-Z0-9_]*)(?:\s|\z)/, line)

  @doc """
  Loads `runtime_path` for `:prod` with a placeholder for each listed name.
  Returns `:ok`, or `{:error, message}` that names the setting runtime.exs needs.
  No real value is ever used; the env is restored after.
  """
  def missing(runtime_path, names) do
    if File.exists?(runtime_path) do
      with_placeholders(Enum.map(names, &elem(&1, 0)), fn ->
        Config.Reader.read!(runtime_path, env: :prod)
        :ok
      end)
    else
      :ok
    end
  end

  # Runs `fun` with a placeholder in each env var of `keys`, gives `{:error, message}` when it raises, and restores
  # each var after.
  defp with_placeholders(keys, fun) do
    saved = Map.new(keys, &{&1, System.get_env(&1)})

    try do
      Enum.each(keys, &System.put_env(&1, placeholder(&1)))
      fun.()
    rescue
      e -> {:error, Exception.message(e)}
    after
      Enum.each(saved, fn
        {key, nil} -> System.delete_env(key)
        {key, value} -> System.put_env(key, value)
      end)
    end
  end

  @doc """
  The listed names, not marked `# compose`, that no file under `dirs` reads: as `"NAME"`, or as a dollar sign and
  `{NAME` in a script. This file holds no dollar sign: Gitea's fill changes each one in test/**.
  """
  def unused(names, dirs) do
    text =
      dirs
      |> Enum.flat_map(&Path.wildcard(Path.join(&1, "**/*")))
      |> Enum.filter(&File.regular?/1)
      |> Enum.map_join("\n", &File.read!/1)

    for {name, marks} <- names,
        :compose not in marks,
        not String.contains?(text, [~s("#{name}"), <<36, ?{>> <> name]),
        do: name
  end

  defp placeholder("SECRET_KEY_BASE"), do: String.duplicate("x", 64)
  defp placeholder(name) when name in ~w(PORT POOL_SIZE NO_CI_STARTED_AFTER), do: "1"

  defp placeholder(name),
    do: if(String.ends_with?(name, "_URL"), do: "ecto://u:p@localhost/db", else: "x")
end

defmodule ProdSettingsTest do
  # Not async: the checks set and restore process-wide env vars.
  use ExUnit.Case, async: false

  @fixtures "test/fixtures/prod_settings"

  describe "the app" do
    setup do: %{names: ProdSettings.names(".env.example")}

    test "config/runtime.exs gets every setting it needs from .env.example", %{
      names: names
    } do
      assert ProdSettings.missing("config/runtime.exs", names) == :ok
    end

    test ".env.example lists no name the code does not read", %{names: names} do
      assert ProdSettings.unused(names, ["config", "lib", "scripts"]) == []
    end

    # One list of the setting names (conductor#328): make start passes the names that Conductor.Start.EnvExample
    # reads, and these checks read the same names from the same file.
    test "make start passes each name that these checks read from .env.example", %{names: names} do
      assert Conductor.Start.EnvExample.names() == Enum.map(names, &elem(&1, 0)) |> Enum.uniq()
    end
  end

  describe "the checks, on fixtures" do
    test "pass when the list matches runtime.exs" do
      names = ProdSettings.names("#{@fixtures}/match.names")
      assert ProdSettings.missing("#{@fixtures}/runtime.exs", names) == :ok
      assert ProdSettings.unused(names, [@fixtures]) == []
    end

    test "fail and name a setting runtime.exs needs that the list lacks" do
      names = ProdSettings.names("#{@fixtures}/lacks.names")
      assert {:error, message} = ProdSettings.missing("#{@fixtures}/runtime.exs", names)
      assert message =~ "MISSING_NAME"
    end

    test "fail and name a listed name no file reads" do
      names = ProdSettings.names("#{@fixtures}/unused.names")
      assert ProdSettings.unused(names, [@fixtures]) == ["UNUSED_NAME"]
    end

    test "pass when runtime.exs is missing" do
      assert ProdSettings.missing("#{@fixtures}/none.exs", []) == :ok
    end

    test "read the marks and skip comments" do
      assert ProdSettings.names("#{@fixtures}/match.names") == [
               {"DATABASE_URL", []},
               {"SECRET_KEY_BASE", []},
               {"MISSING_NAME", []},
               {"GITEA_NETWORK", [:compose]}
             ]
    end

    test "use placeholders and restore the env" do
      System.delete_env("MISSING_NAME")
      names = ProdSettings.names("#{@fixtures}/match.names")
      assert ProdSettings.missing("#{@fixtures}/runtime.exs", names) == :ok
      assert System.get_env("MISSING_NAME") == nil
    end
  end
end
