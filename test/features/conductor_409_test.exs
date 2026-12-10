defmodule Conductor.Features.Conductor409Test do
  # dendral/conductor#409: the ToolPolicy reads a written set of shell shapes (the grammar of
  # `Conductor.Authorizer.ShellLine`). It refuses each forbidden command of a text rule in each shape, refuses a
  # command that hides a forbidden word in eval, sh -c, $(...), backticks or base64 -d, and lets each near miss pass.
  # Each scenario is a StreamData property over the generators of `Conductor.Test.ShellShapes`, for the TechLead and
  # an Engineer.
  #
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-409.feature"
  use ExUnitProperties

  alias Conductor.Authorizer
  alias Conductor.Authorizer.ToolPolicy
  alias Conductor.Scope
  alias Conductor.Test.ShellShapes

  @scopes [
    Scope.for_account("dendral-tech-lead", :tech_lead),
    Scope.for_engineer("conductor#409")
  ]

  defgiven ~r/^a forbidden command of a text rule, wrapped in any shape of the grammar\z/,
           _,
           _state do
    {:ok, %{calls: ShellShapes.forbidden_in_shape()}}
  end

  defgiven ~r/^a forbidden word inside eval, bash -c, sh -c, .+, backticks or base64 -d\z/,
           _,
           _state do
    {:ok, %{calls: ShellShapes.hidden()}}
  end

  defgiven ~r/^an allowed command in any shape of the grammar, such as a push to the Card's branch\z/,
           _,
           _state do
    {:ok, %{calls: ShellShapes.allowed_in_shape()}}
  end

  defwhen ~r/^the ToolPolicy reads the call\z/, _, _state do
    read = fn line ->
      Enum.map(@scopes, &Authorizer.authorize_command(&1, ShellShapes.call(line), []))
    end

    {:ok, %{read: read}}
  end

  defthen ~r/^it refuses the call with the rule's reason\z/, _, %{calls: calls, read: read} do
    check all({rule, line} <- calls, max_runs: 300) do
      use = ToolPolicy.rule(rule).use

      for answer <- read.(line) do
        assert {:refused, ^rule, ^use} = answer, "#{inspect(line)}: #{inspect(answer)}"
      end
    end
  end

  defthen ~r/^it refuses the call, and its use line names the plain form\z/,
          _,
          %{calls: calls, read: read} do
    check all({rule, line, plain} <- calls, max_runs: 300) do
      for answer <- read.(line) do
        assert {:refused, ^rule, use} = answer, "#{inspect(line)}: #{inspect(answer)}"
        assert use =~ "plain form", line
        assert String.contains?(use, "`#{plain}`"), "#{inspect(line)}: #{use}"
        assert String.ends_with?(use, ToolPolicy.rule(rule).use), use
      end
    end
  end

  defthen ~r/^it lets the call pass\z/, _, %{calls: calls, read: read} do
    check all(line <- calls, max_runs: 300) do
      assert read.(line) == [:ok, :ok], line
    end
  end
end
