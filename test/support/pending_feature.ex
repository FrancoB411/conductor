defmodule Conductor.PendingFeature do
  @moduledoc """
  The stub tests of a Card that Conductor has not built yet (conductor#138).

  `use Conductor.PendingFeature, file: "conductor-<n>.feature"` reads the feature file of the Card, as a Cabbage module
  does. Each `pending "<scenario>"` registers one test of that scenario with no body, tagged `:pending` and of the type
  `:scenario`, so `mix test` skips it (test/test_helper.exs), `mix test --only pending` lists it, and
  `Conductor.Features` counts the feature file as run. The comment above each `pending` holds the Card, the guide
  section and the instructions; `Conductor.PendingStubs` reads them. The Card that builds the feature replaces the
  stub with a Cabbage test.
  """

  alias Conductor.Features

  defmacro __using__(opts) do
    file = Keyword.fetch!(opts, :file)

    quote do
      use ExUnit.Case, async: true
      import Conductor.PendingFeature, only: [pending: 1]
      @pending_feature Conductor.PendingFeature.scenarios(unquote(file))
    end
  end

  @doc "The scenarios of a feature file of `Conductor.Features.dir/0`, as a map of name to line."
  def scenarios(file) do
    path = Path.join(Features.dir(), file)
    Map.new(Features.file_scenarios(path))
  end

  @doc ~S(Registers one pending scenario test with no body: `pending "<scenario name>"`.)
  defmacro pending(scenario) do
    quote bind_quoted: [scenario: scenario] do
      line = Conductor.PendingFeature.line!(@pending_feature, scenario, __ENV__)

      # `describe` names the scenario, as Cabbage does, so Conductor.Features matches the test to the feature file.
      describe scenario do
        name =
          ExUnit.Case.register_test(__MODULE__, __ENV__.file, line, :scenario, scenario, [
            :pending,
            :not_implemented
          ])

        def unquote(name)(_), do: flunk("Pending: the Card that the stub names builds it")
      end
    end
  end

  @doc false
  def line!(scenarios, scenario, env) do
    case Map.fetch(scenarios, scenario) do
      {:ok, line} ->
        line

      :error ->
        raise CompileError,
          file: env.file,
          line: env.line,
          description:
            "no scenario #{inspect(scenario)} in the feature file; its scenarios are " <>
              Enum.map_join(scenarios, ", ", fn {name, _} -> inspect(name) end)
    end
  end
end
