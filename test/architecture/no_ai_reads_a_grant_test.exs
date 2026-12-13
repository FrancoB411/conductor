defmodule Conductor.Architecture.NoAIReadsAGrantTest do
  @moduledoc """
  No AI reads a grant (docs/decisions/0020-tool-policy.md, Alternatives; guides/architecture/tool-policy.md, section 4).
  `Conductor.Authorizer.GrantLine` reads each line of the Owner with fixed forms only, also "yes" and "build <n>"
  (conductor#447): "yes" grants only the Card that the last line of the TechLead's last reply offers, in the fixed form
  "Start card <repo>#<n>: <title>?" (conductor#461). The caller hands in that reply, the one that the Owner saw, and a
  fixed regex reads it, never a model.

  The test reads the compiled code of `GrantLine` and of each module of Conductor that it calls, and so on, and lists
  every module that they call. Each module must be on the two lists below: the pure modules of Conductor that read a
  line, and the modules of Elixir and Erlang that compute with no process, no file, no port and no network. So a call
  to an AI session, to an HTTP client or to any other process fails the test, and its message names the module.
  """

  use ExUnit.Case, async: true

  # The modules of Conductor that read a grant line: no process, no store, no network.
  @readers MapSet.new([
             Conductor.Authorizer.GrantLine,
             Conductor.Authorizer.ToolPolicy,
             Conductor.Authorizer.ShellLine,
             Conductor.Scope
           ])

  # The modules of Elixir and Erlang that compute on terms only.
  @pure MapSet.new([
          :erlang,
          :lists,
          :maps,
          :elixir_erl_pass,
          Access,
          ArgumentError,
          Base,
          Enum,
          Integer,
          Kernel,
          List,
          Map,
          MapSet,
          Path,
          Regex,
          String,
          String.Chars
        ])

  test "the grant line reads each line with fixed forms, and calls no AI and no other process" do
    {conductor, outside} = reach([Conductor.Authorizer.GrantLine], MapSet.new(), MapSet.new())

    assert MapSet.difference(conductor, @readers) == MapSet.new(),
           "GrantLine now reaches these modules of Conductor, which a grant line must not call: " <>
             "#{inspect(MapSet.to_list(MapSet.difference(conductor, @readers)))}. No AI reads a grant (decision 0020)."

    assert MapSet.difference(outside, @pure) == MapSet.new(),
           "GrantLine now calls these modules outside Conductor: " <>
             "#{inspect(MapSet.to_list(MapSet.difference(outside, @pure)))}. A grant line computes on its words " <>
             "only; no AI reads a grant (decision 0020)."
  end

  # Each module that `todo` calls, and the modules they call: those of Conductor, and those outside it.
  defp reach([], conductor, outside), do: {conductor, outside}

  defp reach([module | todo], conductor, outside) do
    conductor = MapSet.put(conductor, module)
    {ours, others} = module |> calls() |> Enum.split_with(&conductor?/1)
    new = Enum.reject(ours, &(MapSet.member?(conductor, &1) or &1 in todo))
    reach(todo ++ new, conductor, MapSet.union(outside, MapSet.new(others)))
  end

  defp conductor?(module), do: String.starts_with?(Atom.to_string(module), "Elixir.Conductor")

  # The modules of each remote call in the compiled code of `module`. It reads the .beam file on disk, as the coverage
  # run of CI loads each module from memory, with no file.
  defp calls(module) do
    beam = :code.where_is_file(~c"#{module}.beam")

    {:ok, {_module, [abstract_code: {:raw_abstract_v1, forms}]}} =
      :beam_lib.chunks(beam, [:abstract_code])

    remote(forms, MapSet.new())
  end

  defp remote({:call, _line, {:remote, _at, {:atom, _a, module}, _function}, args}, acc),
    do: remote(args, MapSet.put(acc, module))

  # A module in a variable could be any module, so the test names it as a module outside the lists.
  defp remote({:call, _line, {:remote, _at, _module, _function}, args}, acc),
    do: remote(args, MapSet.put(acc, :"a module in a variable"))

  defp remote(term, acc) when is_tuple(term), do: remote(Tuple.to_list(term), acc)
  defp remote(terms, acc) when is_list(terms), do: Enum.reduce(terms, acc, &remote/2)
  defp remote(_term, acc), do: acc
end
