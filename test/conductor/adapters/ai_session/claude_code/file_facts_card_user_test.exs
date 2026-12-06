defmodule Conductor.Adapters.AISession.ClaudeCode.FileFactsCardUserTest do
  # conductor#126 with conductor#107: the clone of a Card's Engineer is in the Card user's private home, so the file
  # facts run as that user. Unit level: the stand-in sudo records each call and runs it as the user of the test.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup

  @moduletag :tmp_dir
  @card "conductor#126"

  setup %{tmp_dir: tmp} do
    homes = TestSetup.card_users(tmp)
    log = Path.join(tmp, "sudo.log")
    System.put_env("FAKE_SUDO_LOG", log)
    on_exit(fn -> System.delete_env("FAKE_SUDO_LOG") end)

    clone = Path.join(TestSetup.card_home(homes, @card), "conductor-126")
    {_out, 0} = System.cmd("git", ["init", "--quiet", clone])
    File.write!(Path.join(clone, ".gitignore"), ".envrc\n")
    {:ok, log: log}
  end

  test "the Card's Linux user reads the facts of a file in its clone", %{log: log} do
    assert %{inside: true, ignored: true, relative: ".envrc"} =
             ClaudeCode.file_facts(@card, ".envrc")

    assert %{inside: true, ignored: false} = ClaudeCode.file_facts(@card, "lib/x.ex")
    assert %{inside: false} = ClaudeCode.file_facts(@card, "../other/x.ex")

    calls = File.read!(log)
    user = "card-conductor-126"
    assert calls =~ ~r/-u #{user} .*realpath -m --/
    assert calls =~ ~r/-u #{user} .*git -C .* check-ignore/
  end
end
