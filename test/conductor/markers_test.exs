defmodule Conductor.MarkersTest do
  @moduledoc "`use Conductor.Command` and `use Conductor.Query` mark a module and add nothing else (conductor#12)."

  use ExUnit.Case, async: true

  @markers [
    {Conductor.Command, Conductor.MarkersTest.MarkedCommand},
    {Conductor.Query, Conductor.MarkersTest.MarkedQuery}
  ]

  for {marker, name} <- @markers do
    @marker marker
    @name name

    test "#{inspect(marker)} adds no function to the module it marks" do
      # The module is built here, at test time, so the marker's macro runs under the coverage tool.
      source =
        quote do
          defmodule unquote(@name) do
            use unquote(@marker)
          end
        end

      {{:module, name, _binary, _result}, _binding} = Code.eval_quoted(source)

      assert name == @name
      assert name.__info__(:functions) == []
    end
  end
end
