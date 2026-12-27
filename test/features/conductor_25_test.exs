defmodule Conductor.Features.Conductor25Test do
  # dendral/conductor#25: the copied code check catches a copied 3-line function (mass 20), and master passes it.
  # Each step runs Credo with the settings of .credo.exs (Conductor.CodeSimple).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # async: false: the second scenario runs Credo on the whole repo, and Credo keeps its run state in shared processes.
  use Cabbage.Feature, async: false, file: "conductor-25.feature"

  # The second scenario runs all of Credo on the whole repo: about 16 s on a free machine, and over ExUnit's 60 s on a
  # busy CI runner (the first CI run of conductor#123). A tuple, not `timeout: ...`: Cabbage runs each module tag as a
  # step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  alias Conductor.CodeSimple
  alias Credo.Check.Design.DuplicatedCode

  # Scenario: A copied 3-line pipe fails the build

  defgiven ~r/^a pull request that copies a 3-line pipe function from one module into another\z/,
           _,
           _ do
    {:ok, %{sources: CodeSimple.copied_sources()}}
  end

  # The credo step of mix precommit: an issue of a check in the enabled list fails `mix credo --strict`.
  defwhen ~r/^the Engineer runs mix precommit\z/, _, %{sources: sources} do
    {:ok, %{issues: CodeSimple.check_issues(DuplicatedCode, sources)}}
  end

  defthen ~r/^the build fails and names both places\z/, _, %{issues: issues} do
    CodeSimple.assert_names_both_places(issues)
  end

  # Scenario: Master passes the lower limit

  defgiven ~r/^master with this pull request\z/, _, _ do
    assert CodeSimple.credo_params(DuplicatedCode)[:mass_threshold] == 20
    :ok
  end

  # Contract: the real repo, read by the real `mix credo --strict` with .credo.exs.
  defwhen ~r/^the Engineer runs mix credo --strict\z/, _, _ do
    {:ok, %{issues: CodeSimple.credo_issues(["--strict"])}}
  end

  defthen ~r/^it reports 0 issues\z/, _, %{issues: issues} do
    assert Enum.map(issues, &{&1.check, &1.filename, &1.line_no}) == []
  end
end
