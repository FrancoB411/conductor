defmodule Conductor.Architecture.OnlyStartUpReadsEnvTest do
  @moduledoc """
  Only the start-up code reads or writes the OS env (guides/architecture/modules.md, section 10; conductor#259).
  `Conductor.SettingsRules` holds the check, its list of start-up modules and its limit.
  """

  use ExUnit.Case, async: true

  alias Conductor.SettingsRules

  test "only the start-up modules of lib/ read the OS env" do
    breaks = SettingsRules.env_breaks()

    assert breaks == [],
           "Only the start-up code reads the OS env (guides/architecture/modules.md, section 10). Read the setting " <>
             "from config/ instead:\n" <> Enum.join(breaks, "\n")
  end

  test "each start-up module exists" do
    for {path, _reason} <- SettingsRules.start_up(),
        do: assert(File.exists?(path), "#{path} is on the list but is gone")
  end

  test "each form of an env call counts, and a doc or another call does not" do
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

    assert SettingsRules.env_calls("lib/fixture.ex", source) == [
             "lib/fixture.ex:4: Conductor.Adapters.Fixture calls System.get_env",
             "lib/fixture.ex:5: Conductor.Adapters.Fixture calls System.fetch_env!",
             "lib/fixture.ex:6: Conductor.Adapters.Fixture calls System.get_env",
             "lib/fixture.ex:7: Conductor.Adapters.Fixture calls System.put_env",
             "lib/fixture.ex:8: Conductor.Adapters.Fixture calls System.fetch_env"
           ]
  end
end
