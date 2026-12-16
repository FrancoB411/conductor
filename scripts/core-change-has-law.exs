# The law gate of the decision core (conductor#474): it fails when the branch changes a path of
# scripts/decision-core.txt and no file of test/laws/, and it names each core file. The step "A core change has its law"
# of the job laws and `mix precommit` run it. Each caller gives its own base, and the script compares with the merge
# base of it and HEAD: CI gives the master commit that its step "Code changed?" read (conductor#368), and
# `mix precommit` gives origin/master. The script reads no master itself. It is Elixir, not shell
# (config/shell-scripts.allowed), and needs no deps.
#
#   usage: elixir scripts/core-change-has-law.exs --compare-branch=<base>
fail = fn message, code ->
  IO.puts(:stderr, message)
  System.halt(code)
end

base =
  case System.argv() do
    ["--compare-branch=" <> base] when base != "" -> base
    _other -> fail.("usage: elixir scripts/core-change-has-law.exs --compare-branch=<base>", 2)
  end

core =
  __DIR__
  |> Path.join("decision-core.txt")
  |> File.read!()
  |> String.split("\n", trim: true)
  |> Enum.map(&String.trim/1)
  |> Enum.reject(&(&1 == "" or String.starts_with?(&1, "#")))

{diff, code} = System.cmd("git", ["diff", "--name-only", "#{base}...HEAD"], stderr_to_stdout: true)
if code != 0, do: fail.("git diff with #{base} failed:\n#{diff}", 2)

files = String.split(diff, "\n", trim: true)

in_core? = fn file ->
  Enum.any?(core, fn path ->
    if String.ends_with?(path, "/"), do: String.starts_with?(file, path), else: file == path
  end)
end

changed_core = Enum.filter(files, in_core?)
law? = Enum.any?(files, &String.starts_with?(&1, "test/laws/"))

cond do
  changed_core == [] ->
    IO.puts("No file of the decision core changed: no law is required.")

  law? ->
    IO.puts("The decision core changed, and so did a law of test/laws/:")
    Enum.each(changed_core, &IO.puts("  #{&1}"))

  true ->
    fail.(
      """
      These files of the decision core changed, and no file of test/laws/ did:
      #{Enum.map_join(changed_core, "\n", &"  #{&1}")}
      For each rule that the change adds or changes, add or change a law in test/laws/: a property test, and a Lean
      proof through Lynx where Lynx translates the code. A core change that Lynx cannot translate still needs its
      property law: name in the pull request text each core change that Lynx cannot translate.
      guides/architecture/changing-code.md#each-change-of-the-core-comes-with-a-law tells why.
      """,
      1
    )
end
