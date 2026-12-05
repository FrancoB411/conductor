defmodule Conductor.Architecture.OnlyStartUpReadsEnvTest do
  @moduledoc """
  Only the start-up code reads or writes the OS env (guides/architecture/modules.md, section 10; conductor#259). Every
  other module of lib/ gets its settings from `config/`, so no setting hides in a `System.get_env` call. The failure
  names the file, the line and the module of each call outside the start-up modules.

  The scan finds each call of `System.get_env`, `System.fetch_env`, `System.fetch_env!` and `System.put_env`, as a
  call or a capture, by the walk of the Credo checks (`Conductor.Check.Calls`). It cannot see a call through a
  variable (`mod.get_env()`); `Conductor.Check.NoDynamicCall` fails the build on that.
  """

  use ExUnit.Case, async: true

  # The walk of credo/checks/ is not part of the app: test/test_helper.exs loads it before the first test.
  @compile {:no_warn_undefined, Conductor.Check.Calls}

  alias Conductor.Check.Calls

  # The start-up modules, each with its reason. Keep this list and guides/architecture/modules.md, section 10, alike.
  @start_up %{
    "lib/conductor/start.ex" => "the start command reads the env that it hands to the release",
    "lib/conductor/application.ex" =>
      "the application reads RELEASE_NAME to tell a release from mix",
    "lib/conductor/tokens.ex" =>
      "the token hand-off reads the token that the start command handed over",
    "lib/conductor/runtime/deploy/settings.ex" =>
      "the boot loads ~/conductor/.env into the env, for config/runtime.exs"
  }

  @env_calls ~w(System.get_env System.fetch_env System.fetch_env! System.put_env)

  @doc "Each read or write of the OS env in `source`, as `\"<path>:<line>: <module> calls <call>\"`."
  def env_calls(path, source) do
    Calls.breaks(path, source, &(&1.call in @env_calls))
  end

  test "only the start-up modules of lib/ read the OS env" do
    breaks =
      for path <- Enum.sort(Path.wildcard("lib/**/*.ex")),
          path not in Map.keys(@start_up),
          found <- env_calls(path, File.read!(path)),
          do: found

    assert breaks == [],
           "Only the start-up code reads the OS env (guides/architecture/modules.md, section 10). Read the setting " <>
             "from config/ instead:\n" <> Enum.join(breaks, "\n")
  end

  test "each start-up module exists" do
    for {path, _reason} <- @start_up,
        do: assert(File.exists?(path), "#{path} is on the list but is gone")
  end

  test "a fixture module that reads the env fails, and names the module and the line" do
    source = """
    defmodule Conductor.Adapters.Fixture do
      @moduledoc "System.get_env in a doc is no call."
      alias System, as: Sys
      def a, do: System.get_env("GITEA_ORG")
      def b, do: Sys.fetch_env!("GITEA_URL")
      def c, do: &System.get_env/1
      def d, do: System.put_env("A", "b")
      def e, do: System.fetch_env("A")
      def f, do: Application.get_env(:conductor, :x)
    end
    """

    assert env_calls("lib/fixture.ex", source) == [
             "lib/fixture.ex:4: Conductor.Adapters.Fixture calls System.get_env",
             "lib/fixture.ex:5: Conductor.Adapters.Fixture calls System.fetch_env!",
             "lib/fixture.ex:6: Conductor.Adapters.Fixture calls System.get_env",
             "lib/fixture.ex:7: Conductor.Adapters.Fixture calls System.put_env",
             "lib/fixture.ex:8: Conductor.Adapters.Fixture calls System.fetch_env"
           ]
  end
end
