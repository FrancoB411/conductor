defmodule Conductor.Adapters.GitHostTest do
  @moduledoc "The shared read of many items through the Git host (conductor#722)."
  use ExUnit.Case, async: true

  alias Conductor.Adapters.GitHost

  doctest GitHost, only: [read_each: 2]

  test "Zero: read_each with no item gives an empty list" do
    assert GitHost.read_each([], fn _item -> flunk("read") end) == {:ok, []}
  end

  test "One: read_each with one item gives its result, or its error" do
    assert GitHost.read_each([1], &{:ok, &1 * 10}) == {:ok, [10]}
    assert GitHost.read_each([1], &{:error, &1}) == {:error, 1}
  end
end
