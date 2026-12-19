defmodule Conductor.MarkersTest do
  @moduledoc """
  `use Conductor.Query` marks a module and adds nothing else (conductor#12). `use Conductor.Command` marks a module and
  adds only `__params__/1`, which turns a job's args into the params of `run/2` (conductor#249).
  """

  use ExUnit.Case, async: true

  # Each module is built here, at test time, so the marker's macro runs under the coverage tool.
  test "Conductor.Query adds no function to the module it marks" do
    {{:module, name, _binary, _result}, _binding} =
      Code.eval_quoted(
        quote do
          defmodule Conductor.MarkersTest.MarkedQuery do
            use Conductor.Query
          end
        end
      )

    assert name.__info__(:functions) == []
  end

  test "Conductor.Command adds only __params__/1 to the module it marks" do
    {{:module, name, _binary, _result}, _binding} =
      Code.eval_quoted(
        quote do
          defmodule Conductor.MarkersTest.MarkedCommand do
            use Conductor.Command, name: :marked, optional: [review: "review"]
          end
        end
      )

    assert name.__info__(:functions) == [__params__: 1]
    assert name.__params__(%{"card" => "c#1", "review" => "abc"}) == %{card: "c#1", review: "abc"}
    assert name.__params__(%{"card" => "c#1", "command" => "marked"}) == %{card: "c#1"}
  end

  # conductor#574: ObanUniqueJob keys a fix Command by the params it declares as its input, so each one must be a param.
  test "Conductor.Command fails the compile on an input that is no param, and names it" do
    error =
      assert_raise ArgumentError, fn ->
        Code.eval_quoted(
          quote do
            defmodule Conductor.MarkersTest.WrongInput do
              use Conductor.Command, name: :wrong_input, params: [card: "card"], input: [:head]
            end
          end
        )
      end

    assert Exception.message(error) =~ "[:head]"
    assert Exception.message(error) =~ "WrongInput"
  end
end
