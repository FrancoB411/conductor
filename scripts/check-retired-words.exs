# The word check of CI (conductor#54): the build fails on each word of priv/retired_words.txt. Conductor.RetiredWords
# does the reading; this script is the name that CI calls. The build also fails on a guide or a prompt in which data acts
# (conductor#787), which Conductor.Core.DataActs finds. The script is Elixir, not shell (config/shell-scripts.allowed),
# and it runs these modules with plain elixir, so it needs no `mix deps.get`, and CI runs it on every pull request.
# usage: elixir scripts/check-retired-words.exs [git work tree]   (default: the current folder)
Code.require_file("../lib/conductor/core/helpers/prose.ex", __DIR__)
Code.require_file("../lib/conductor/core/data_acts.ex", __DIR__)
Code.require_file("../lib/conductor/retired_words.ex", __DIR__)

{code, lines} =
  Conductor.RetiredWords.check(List.first(System.argv(), "."), &Conductor.Core.DataActs.find/1)

Enum.each(lines, &IO.puts/1)
System.halt(code)
