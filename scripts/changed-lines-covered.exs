# The changed-line gate (conductor#415): it fails when a line that the branch changes has no test cover, and it names
# the file and each line. The CI step "Changed lines are covered" and `mix precommit` run this one diff-cover line, so
# the two cannot drift. Each caller gives its own base, and diff-cover compares with the merge base of it and HEAD.
# CI gives the master commit that its step "Code changed?" read (conductor#368); `mix precommit` gives origin/master.
# The script reads no master itself. It is Elixir, not shell (config/shell-scripts.allowed), and needs no deps.
#
#   usage: elixir scripts/changed-lines-covered.exs --compare-branch=<base>
#
# It reads cover/cobertura.xml, which `mix test.partitions --cover` writes, and writes its HTML report to
# diff-cover-report.html. A test can give --diff-file=<file> in place of the base, and DIFF_COVER_REPORT and
# DIFF_COVER_HTML in place of the two paths.
fail = fn message, code ->
  IO.puts(:stderr, message)
  System.halt(code)
end

base =
  case System.argv() do
    ["--compare-branch=" <> rest = arg] when rest != "" -> arg
    ["--diff-file=" <> rest = arg] when rest != "" -> arg
    _other -> fail.("usage: elixir scripts/changed-lines-covered.exs --compare-branch=<base>", 2)
  end

# An old diff-cover, such as 9.2, has no --format; the diff-cover of the devShell of flake.nix has it.
diff_cover = System.find_executable("diff-cover")
{help, _code} = if diff_cover, do: System.cmd(diff_cover, ["--help"]), else: {"", 1}

unless help =~ "--format",
  do: fail.("No diff-cover with --format on the PATH: run this in the devShell of flake.nix (nix develop).", 1)

report = System.get_env("DIFF_COVER_REPORT", "cover/cobertura.xml")
html = System.get_env("DIFF_COVER_HTML", "diff-cover-report.html")

{_out, code} =
  System.cmd(diff_cover, [report, base, "--fail-under=100", "--format", "html:" <> html],
    into: IO.stream(),
    stderr_to_stdout: true
  )

System.halt(code)
