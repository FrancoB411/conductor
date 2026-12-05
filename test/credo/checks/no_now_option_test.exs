defmodule Conductor.Check.NoNowOptionTest do
  @moduledoc "The check fails on each :now option in lib/ (credo/checks/no_now_option.ex)."

  use Credo.Test.Case

  alias Conductor.Check.NoNowOption

  test "a call that passes now: fails, with the module, the call and the line" do
    """
    defmodule Conductor.Core.Stops do
      def due(stop, at), do: Conductor.Core.Stops.Open.open?(stop, limit: 3, now: at)
    end
    """
    |> to_source_file("lib/conductor/core/stops.ex")
    |> run_check(NoNowOption)
    |> assert_issue(fn issue ->
      assert issue.line_no == 2
      assert issue.trigger == "Conductor.Core.Stops.Open.open?"
      assert issue.message =~ "Conductor.Core.Stops"
    end)
  end

  test "a read of the option with Keyword or opts[:now] fails" do
    """
    defmodule Conductor.Core.Stops do
      def a(opts), do: Keyword.get(opts, :now)
      def b(opts), do: opts[:now]
      def c(opts), do: Keyword.validate!(opts, [:now, limit: 3])
    end
    """
    |> to_source_file("lib/conductor/core/stops.ex")
    |> run_check(NoNowOption)
    |> assert_issues(fn issues ->
      assert Enum.map(issues, & &1.line_no) |> Enum.sort() == [2, 3, 4]
    end)
  end

  test "a struct, a map or a type with a now field, and a file outside lib/, pass" do
    """
    defmodule Conductor.Core.Facts.Clock do
      @type t :: %__MODULE__{now: DateTime.t()}
      defstruct now: nil
      def new(at), do: %__MODULE__{now: at}
      def map(at), do: Map.merge(%{now: at}, %{})
      def read(%{now: now}), do: now
    end
    """
    |> to_source_file("lib/conductor/core/facts/clock.ex")
    |> run_check(NoNowOption)
    |> refute_issues()

    "defmodule T do\n  def t(at), do: f(now: at)\nend\n"
    |> to_source_file("test/t_test.exs")
    |> run_check(NoNowOption)
    |> refute_issues()
  end
end
