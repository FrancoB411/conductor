defmodule Conductor.Architecture.CoreReadsNoRuntimeConfigTest do
  @moduledoc """
  Core reads no app config at run time (guides/architecture/modules.md, section 5: Core holds only pure functions;
  conductor#259). `Conductor.SettingsRules` holds the check.
  """

  use ExUnit.Case, async: true

  alias Conductor.SettingsRules

  test "no module of lib/conductor/core/ reads app config at run time" do
    breaks = SettingsRules.core_breaks()

    assert breaks == [],
           "Core holds only pure functions (guides/architecture/modules.md, section 5), so it reads no app config " <>
             "at run time. Pass the value in as an argument, or read it with Application.compile_env:\n" <>
             Enum.join(breaks, "\n")
  end

  test "each form of a run-time read counts, and a compile-time read passes" do
    source = """
    defmodule Conductor.Core.Fixture do
      @config Application.compile_env!(:conductor, __MODULE__)
      def a, do: Application.get_env(:conductor, :x)
      def b, do: Application.fetch_env!(:conductor, :x)
      def c, do: &Application.fetch_env/2
      def d, do: @config
    end
    """

    assert SettingsRules.config_reads("lib/conductor/core/fixture.ex", source) == [
             "lib/conductor/core/fixture.ex:3: Conductor.Core.Fixture calls Application.get_env",
             "lib/conductor/core/fixture.ex:4: Conductor.Core.Fixture calls Application.fetch_env!",
             "lib/conductor/core/fixture.ex:5: Conductor.Core.Fixture calls Application.fetch_env"
           ]
  end
end
