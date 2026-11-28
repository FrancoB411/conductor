defmodule Conductor.Architecture.BoundaryOptionsTest do
  @moduledoc """
  Fails when a file under `lib/` switches the boundary check off (guides/architecture/boundary.md, "How Conductor
  Keeps the Rules"). The failure names the file and the option.
  """

  use ExUnit.Case, async: true

  @options [
    {"dirty_xrefs", ~r/\bdirty_xrefs\b/},
    {"ignore?", ~r/\bignore\?/},
    {"exports: :all", ~r/\bexports:\s*\{?\s*:all\b/},
    {"check: false", ~r/\b(in|out):\s*false\b/},
    {"type: :relaxed", ~r/\btype:\s*:relaxed\b/}
  ]

  @doc "Gives the options of `@options` that `source` holds."
  def options_in(source) do
    for {name, pattern} <- @options, Regex.match?(pattern, source), do: name
  end

  test "no file under lib/ switches the boundary check off" do
    breaks =
      for file <- Path.wildcard("lib/**/*.{ex,exs}"),
          option <- options_in(File.read!(file)),
          do: "#{file}: #{option}"

    assert breaks == [], "These files switch the boundary check off:\n" <> Enum.join(breaks, "\n")
  end

  test "options_in/1 finds each option" do
    assert options_in("use Boundary, dirty_xrefs: [Foo]") == ["dirty_xrefs"]
    assert options_in("use Boundary, ignore?: true") == ["ignore?"]
    assert options_in("use Boundary, exports: :all") == ["exports: :all"]
    assert options_in("use Boundary, exports: {:all, except: [Foo]}") == ["exports: :all"]
    assert options_in("use Boundary, check: [in: false]") == ["check: false"]
    assert options_in("use Boundary, check: [out: false]") == ["check: false"]
    assert options_in("use Boundary, type: :relaxed") == ["type: :relaxed"]
  end

  test "options_in/1 finds nothing in a boundary that keeps the check on" do
    assert options_in("use Boundary, deps: [Foo], exports: [Bar]") == []
  end
end
