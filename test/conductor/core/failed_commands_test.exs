defmodule Conductor.Core.FailedCommandsTest do
  # conductor#284: the text of a failed Command names the Command, its tries and its last error, with no secret.
  use ExUnit.Case, async: true

  alias Conductor.Core.FailedCommands

  doctest FailedCommands

  test "a long error is cut after the redaction, so the text fits in a Stop and keeps its code block" do
    error = "GITEA_TOKEN=s3cr3t " <> String.duplicate("x", 5000)
    text = FailedCommands.text(%{command: "merge", tries: 1, error: error, stopped?: false})
    assert String.length(text) <= 4000
    assert text =~ "failed after 1 try,"
    assert text =~ "GITEA_TOKEN=[REDACTED]"
    refute text =~ "s3cr3t"
    assert String.ends_with?(text, "\n```")
  end
end
