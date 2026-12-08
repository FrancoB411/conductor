defmodule Conductor.Test.TechLeadSessions do
  @moduledoc """
  The TechLead's session as the feature tests of conductor#291 and conductor#362 see it: each start of the `tech-lead`
  session in the log of the stand-in `tmux` (test/support/claude_code_test_setup.ex), and a hand-off file with its
  time of last change.
  """

  @doc "Each line of the stand-in `tmux` log at `log` that starts the `tech-lead` session."
  @spec starts(Path.t()) :: [String.t()]
  def starts(log),
    do:
      log
      |> File.read!()
      |> String.split("\n", trim: true)
      |> Enum.filter(&String.starts_with?(&1, "new-session -d -s tech-lead "))

  @doc "Writes the hand-off `name` into `folder`, with `time` as its last change, and gives its path."
  @spec handoff(Path.t(), String.t(), :calendar.datetime()) :: Path.t()
  def handoff(folder, name, time) do
    path = Path.join(folder, name)
    File.mkdir_p!(folder)
    File.write!(path, "# Hand-off\n")
    File.touch!(path, time)
    path
  end
end
