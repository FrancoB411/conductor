defmodule Conductor.Features.Conductor532Test do
  # dendral/conductor#532: the build keeps every permission in the one policy. `Conductor.OnePolicy` holds the two
  # checks that test/conductor/authorizer/policy_test.exs runs on this clone; the steps give them a new Command or a
  # new module of the API, as a pull request would add them.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-532.feature"

  alias Conductor.Authorizer.Policy
  alias Conductor.Core.CommandNames
  alias Conductor.OnePolicy

  defp actions, do: Enum.map(Policy.list_rules(), & &1.action)

  @guide "guides/architecture/ui-and-operations.md"

  defgiven ~r/^a new Command whose name is no action of the policy\z/, _, _ do
    {:ok,
     %{
       run: fn ->
         OnePolicy.actions_check(
           CommandNames.all() ++ [:paint_card],
           OnePolicy.lib_sources(),
           actions()
         )
       end
     }}
  end

  defgiven ~r/^a module of the API that answers \{:error, :unauthorized\} by itself\z/, _, _ do
    source = """
    defmodule Conductor.Inputs.API.PaintRoute do
      def call(conn, _opts) do
        if conn.assigns.scope.role == :owner, do: :ok, else: {:error, :unauthorized}
      end
    end
    """

    {:ok,
     %{
       run: fn ->
         OnePolicy.permissions_check([{"lib/conductor/inputs/api/paint_route.ex", source}])
       end
     }}
  end

  defwhen ~r/^CI runs the tests\z/, _, %{run: run} do
    {:ok, %{result: run.()}}
  end

  defthen ~r/^the build fails and names the Command and the policy file\z/, _, %{result: result} do
    assert {:error, message} = result
    assert message =~ ":paint_card"
    assert message =~ "lib/conductor/authorizer/policy.ex"
  end

  defthen ~r/^the build fails and names the module and the line\z/, _, %{result: result} do
    assert {:error, message} = result
    assert message =~ "lib/conductor/inputs/api/paint_route.ex:3"
    assert message =~ "Conductor.Inputs.API.PaintRoute"
  end

  defgiven ~r/^ui-and-operations.md at master after the merge\z/, _, _ do
    {:ok, %{guide: File.read!(@guide)}}
  end

  defwhen ~r/^a reader opens section 5\z/, _, %{guide: guide} do
    [_before, rest] = String.split(guide, "\n## 5. ", parts: 2)
    {:ok, %{section: rest |> String.split("\n## ", parts: 2) |> hd()}}
  end

  defthen ~r/^each of the three guards names the check that keeps it\z/, _, %{section: section} do
    # The two guards of the policy name the policy test, and the guard of the loop names the boundary compiler.
    kept = for [_all, path] <- Regex.scan(~r/kept by `([^`]+)`/, section), do: path

    assert Enum.count(kept, &(&1 == "test/conductor/authorizer/policy_test.exs")) >= 2,
           inspect(kept)

    [policy_guard] = Regex.run(~r/^- \*\*One policy:\*\*.*$/m, section)
    assert policy_guard =~ "(kept by the boundary compiler, which `mix.exs` runs)"
    for path <- kept, String.starts_with?(path, "test/"), do: assert(File.exists?(path), path)
  end
end
