defmodule Conductor.Check.NoMessageToOtherProcessTest do
  @moduledoc "The check fails on each message to another module's process (credo/checks/no_message_to_other_process.ex)."

  use Credo.Test.Case

  alias Conductor.Check.NoMessageToOtherProcess
  alias Conductor.CodeSimple

  test "a Commands module that calls send/2 on another process fails, with the module, the call and the line" do
    """
    defmodule Conductor.Commands.Notify do
      def run(pid), do: send(pid, :done)
    end
    """
    |> to_source_file("lib/conductor/commands/notify.ex")
    |> run_check(NoMessageToOtherProcess)
    |> assert_issue(fn issue ->
      assert issue.line_no == 2
      assert issue.trigger == "send"
      assert issue.message =~ "Conductor.Commands.Notify"
    end)
  end

  test "GenServer, Process and :gen_server calls to another process fail" do
    """
    defmodule Conductor.Commands.Many do
      def a, do: GenServer.call(Conductor.Runtime.Keeper, :get)
      def b(pid), do: GenServer.cast(pid, :go)
      def c(pid), do: Process.send_after(pid, :tick, 1_000)
      def d(pid), do: Process.send(pid, :go, [])
      def e(pid), do: :gen_server.call(pid, :get)
    end
    """
    |> to_source_file("lib/conductor/commands/many.ex")
    |> run_check(NoMessageToOtherProcess)
    |> assert_issues(fn issues ->
      assert Enum.map(issues, & &1.line_no) |> Enum.sort() == [2, 3, 4, 5, 6]
    end)
  end

  test "a message to self() or __MODULE__, and a file outside lib/, pass" do
    """
    defmodule Conductor.Runtime.Keeper do
      def a, do: send(self(), :tick)
      def b, do: GenServer.call(__MODULE__, :get)
      def c, do: Process.send_after(self(), :tick, 1_000)
    end
    """
    |> to_source_file("lib/conductor/runtime/keeper.ex")
    |> run_check(NoMessageToOtherProcess)
    |> refute_issues()

    "defmodule T do\n  def t(pid), do: send(pid, :x)\nend\n"
    |> to_source_file("test/t_test.exs")
    |> run_check(NoMessageToOtherProcess)
    |> refute_issues()
  end

  test "a call to a named process passes only when the allowed list of .credo.exs holds its module" do
    named = """
    defmodule Conductor.Commands.Ask do
      alias Conductor.Runtime.Named, as: Keeper
      def a, do: GenServer.call(Conductor.Named, :get)
      def b, do: send(Keeper, :go)
    end
    """

    named
    |> to_source_file("lib/conductor/commands/ask.ex")
    |> run_check(NoMessageToOtherProcess, allowed: [Conductor.Named, Conductor.Runtime.Named])
    |> refute_issues()

    named
    |> to_source_file("lib/conductor/commands/ask.ex")
    |> run_check(NoMessageToOtherProcess, allowed: [])
    |> assert_issues(fn issues ->
      assert Enum.map(issues, & &1.line_no) |> Enum.sort() == [3, 4]
    end)

    # The check runs with the list of .credo.exs, which holds no module yet.
    assert CodeSimple.credo_params(NoMessageToOtherProcess) == [allowed: []]
  end
end
