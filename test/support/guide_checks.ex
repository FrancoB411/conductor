defmodule Conductor.GuideChecks do
  @moduledoc """
  Finds each guide line that names a check file that does not exist (conductor#260). A guide that names a check that
  is not there tells its reader that a rule holds when no code keeps it. `Conductor.Core.CardSpec.check_files/1` reads
  the check files of a line, the same way as it reads a Card's `### Enforced Rules`, and a line that says
  `checked by review:` names none.

  The architecture test `test/architecture/guides_name_existing_checks_test.exs` runs it on each guide, and master
  holds no gap, so only the pull request that makes a gap fails. Only tests call it, so it lives in `test/support/`
  (docs/decisions/0016-no-test-helpers-in-lib.md).
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Core],
    exports: []

  alias Conductor.Core.CardSpec

  @doc """
  One message for each check file that a line of the guides at `paths` names and that does not exist, relative to
  the current directory: the guide, the line, the file, and the two ways out.
  """
  @spec gaps([Path.t()]) :: [String.t()]
  def gaps(paths) do
    for path <- paths,
        {line, n} <- path |> File.read!() |> String.split("\n") |> Enum.with_index(1),
        file <- CardSpec.check_files(line),
        not File.exists?(file) do
      "#{path}:#{n} names the check file `#{file}`, which does not exist. Either add the check, or change " <>
        "the line to `checked by review:` with a reason. The line: #{String.trim(line)}"
    end
  end
end
