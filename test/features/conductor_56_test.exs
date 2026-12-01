defmodule Conductor.Features.Conductor56Test do
  # dendral/conductor#56: mix_unused fails the build on each public function of lib/ that no code of lib/ calls. The
  # steps run the analysis of mix_unused with the settings of mix.exs, as the dev compile of `mix precommit` and CI
  # gives them (Conductor.CodeSimple). The last scenario runs that dev compile on the repo.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-56.feature"

  alias Conductor.CodeSimple

  # The dev compile of the repo can build every dependency from nothing, when _build/dev is empty.
  # Cabbage reads a module tag as one tuple, not as a keyword list.
  @moduletag {:timeout, :timer.minutes(15)}

  # Scenario: A public function with no caller fails the build

  defgiven ~r/^a public function in lib\/ that no module of lib\/ calls\z/, _, _ do
    {:ok,
     %{
       exports: [CodeSimple.export(Conductor.Lonely, :lonely, "lib/conductor/lonely.ex", 3)],
       calls: []
     }}
  end

  # The step of mix precommit that compiles lib/ alone, with the mix_unused compiler and --warnings-as-errors.
  defwhen ~r/^the Engineer runs mix precommit\z/, _, %{exports: exports, calls: calls} do
    assert CodeSimple.unused_compile() in CodeSimple.precommit_steps()
    {:ok, %{result: CodeSimple.unused_result(exports, calls)}}
  end

  defthen ~r/^it fails and names the function, its file and its line\z/, _, %{result: result} do
    assert {:error, [hint]} = result
    assert hint.message == "Conductor.Lonely.lonely/0 is unused"
    assert {hint.file, hint.position} == {"lib/conductor/lonely.ex", 3}
  end

  # Scenario: A function that only a test helper calls fails the build

  defgiven ~r/^a public function in lib\/ that only a module of test\/support\/ calls\z/, _, _ do
    {:ok,
     %{
       exports: [CodeSimple.export(Conductor.Helped, :for_tests, "lib/conductor/helped.ex", 5)],
       calls: [{Conductor.Helper, "test/support/helper.ex", {Conductor.Helped, :for_tests, 0}}]
     }}
  end

  # CI runs the same dev compile as mix precommit. With the repo, the step runs that compile on the repo itself.
  defwhen ~r/^CI runs\z/, _, state do
    assert CodeSimple.unused_compile() in CodeSimple.ci_steps()

    case state do
      %{repo: dir} ->
        {:ok, %{result: CodeSimple.run_unused_compile(dir)}}

      %{exports: exports, calls: calls} ->
        {:ok, %{result: CodeSimple.unused_result(exports, calls)}}
    end
  end

  defthen ~r/^it fails and names the function\z/, _, %{result: result} do
    assert {:error, [hint]} = result
    assert hint.message == "Conductor.Helped.for_tests/0 is unused"
  end

  # Scenario: An exception with its reason passes

  defgiven ~r/^a function on the unused list of mix.exs, with a comment that gives its reason\z/,
           _,
           _ do
    assert {"{Conductor.Release, :migrate, 0}", reason} =
             List.keyfind(CodeSimple.unused_list(), "{Conductor.Release, :migrate, 0}", 0)

    assert reason =~ "bin/conductor eval"

    {:ok,
     %{
       exports: [CodeSimple.export(Conductor.Release, :migrate, "lib/conductor/release.ex", 9)],
       calls: []
     }}
  end

  defthen ~r/^it passes\z/, _, %{result: result} do
    assert result == :ok
  end

  # Scenario: Master passes

  defgiven ~r/^the conductor repo after this Card\z/, _, _ do
    {:ok, %{repo: File.cwd!()}}
  end

  defthen ~r/^the unused check passes, and each line of the unused list has a reason\z/, _, %{
    result: result
  } do
    assert {output, 0} = result
    refute output =~ "is unused"
    refute output =~ "should be private"

    list = CodeSimple.unused_list()
    assert list != []
    assert for({entry, nil} <- list, do: entry) == []
  end
end
