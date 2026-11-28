defmodule Conductor.EveryFeatureRunsTest do
  # A card's scenarios count only when they run, so every feature file has a Cabbage test module that runs it
  # in `mix test` (app-template#11, from the harness check of Dendral-Platform#607).
  # async: false, so ExUnit runs it after every test file is loaded.
  use ExUnit.Case, async: false

  alias Conductor.Features

  test "every feature file runs as a Cabbage test" do
    # A run of only some test files (mix test <file>) has not loaded every feature's module: no verdict then.
    with true <- all_test_files_loaded?(),
         {:error, message} <- Features.check(),
         do: flunk(message)
  end

  defp all_test_files_loaded? do
    loaded =
      for {module, _} <- :code.all_loaded(), do: to_string(module.module_info(:compile)[:source])

    ignored = Mix.Project.config()[:test_ignore_filters]

    "test/**/*_test.exs"
    |> Path.wildcard()
    |> Enum.reject(fn file -> Enum.any?(ignored, & &1.(file)) end)
    |> Enum.all?(&(Path.expand(&1) in loaded))
  end
end
