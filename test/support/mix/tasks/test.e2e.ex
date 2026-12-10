defmodule Mix.Tasks.Test.E2e do
  @shortdoc "Runs one of the two parts of the end-to-end tests"
  @moduledoc """
  Runs one of the two parts of the end-to-end tests (conductor#438, `Conductor.E2eParts`). Each run of the matrix of
  the job e2e of CI runs one part, so the two parts run at the same time.

      mix test.e2e PART

  `PART` is 1 or 2. The task runs `mix test --only e2e` on the test files of the part, and fails when a test fails.
  `mix test --only e2e` still runs both parts in one BEAM, one file after the other.
  """
  use Mix.Task
  use Conductor.Boundaries.Declare, classify_to: Conductor

  alias Conductor.E2eParts

  @impl Mix.Task
  def run([part]) do
    number = String.to_integer(part)

    unless number in E2eParts.numbers(),
      do: Mix.raise("No part #{part}: the parts are #{Enum.join(E2eParts.numbers(), " and ")}.")

    Mix.Task.run("test", E2eParts.args(number))
  end

  def run(_args), do: Mix.raise("Usage: mix test.e2e PART")
end
