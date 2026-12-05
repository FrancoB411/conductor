defmodule Conductor.Architecture.CoreReadsNoRuntimeConfigTest do
  @moduledoc """
  Core reads no app config at run time (guides/architecture/modules.md, section 5; conductor#259): a run-time read is
  a hidden input, so a Core function would stop being pure. A read at compile time (`Application.compile_env`) stays
  allowed: its value is fixed in the compiled module. The failure names the file, the line and the module of each read.

  The scan finds each call of `Application.get_env`, `Application.fetch_env`, `Application.fetch_env!` and
  `Application.get_all_env` in lib/conductor/core/, as a call or a capture, by the walk of the Credo checks
  (`Conductor.Check.Calls`).
  """

  use ExUnit.Case, async: true

  # The walk of credo/checks/ is not part of the app: test/test_helper.exs loads it before the first test.
  @compile {:no_warn_undefined, Conductor.Check.Calls}

  alias Conductor.Check.Calls

  @reads ~w(Application.get_env Application.fetch_env Application.fetch_env! Application.get_all_env)

  @doc "Each run-time read of app config in `source`, as `\"<path>:<line>: <module> calls <call>\"`."
  def config_reads(path, source) do
    Calls.breaks(path, source, &(&1.call in @reads))
  end

  test "no module of lib/conductor/core/ reads app config at run time" do
    breaks =
      for path <- Enum.sort(Path.wildcard("lib/conductor/core/**/*.ex")),
          found <- config_reads(path, File.read!(path)),
          do: found

    assert breaks == [],
           "Core reads no app config at run time (guides/architecture/modules.md, section 5). Pass the value in as " <>
             "an argument, or read it with Application.compile_env:\n" <> Enum.join(breaks, "\n")
  end

  test "a fixture Core module that reads config at run time fails, and a compile-time read passes" do
    source = """
    defmodule Conductor.Core.Fixture do
      @config Application.compile_env!(:conductor, __MODULE__)
      def a, do: Application.get_env(:conductor, :x)
      def b, do: Application.fetch_env!(:conductor, :x)
      def c, do: &Application.fetch_env/2
      def d, do: @config
    end
    """

    assert config_reads("lib/conductor/core/fixture.ex", source) == [
             "lib/conductor/core/fixture.ex:3: Conductor.Core.Fixture calls Application.get_env",
             "lib/conductor/core/fixture.ex:4: Conductor.Core.Fixture calls Application.fetch_env!",
             "lib/conductor/core/fixture.ex:5: Conductor.Core.Fixture calls Application.fetch_env"
           ]
  end
end
