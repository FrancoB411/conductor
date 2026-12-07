defmodule Conductor.Inputs.SessionStartTest do
  # dendral/conductor#310: the start text of a TechLead session holds the communication style guide of dendral/guides,
  # read through the GitHost, and stays under 9,500 characters, a margin under the hook limit of 10,000. When the
  # GitHost gives no guide, or a guide too long, one line that names the guide takes its place.
  # Not async: the tests name the GitHost Adapter in the app's config.
  use ExUnit.Case, async: false
  use Mimic

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Inputs.SessionStart

  @no_guide "Conductor could not give you the communication style guide at this start."

  describe "with the guide on the Gitea twin" do
    setup do
      Twin.new_org()
      BoardActions.use_git_host(Gitea)
    end

    test "a guide of 4,600 characters fits, in full, under 9,500 characters" do
      guide = String.duplicate("Lead with the main point. ", 177)
      Twin.commit_file("guides", "communication-style-guide.md", guide)
      text = SessionStart.text()
      assert text =~ String.trim(guide)
      assert String.length(text) < 9_500
    end

    test "a guide that makes the text reach 9,500 characters gives the line that names it" do
      Twin.commit_file("guides", "communication-style-guide.md", String.duplicate("x", 9_500))
      text = SessionStart.text()
      assert text =~ @no_guide
      refute text =~ "xxxx"
      assert String.length(text) < 9_500
    end

    test "a repo with no guide gives the line that names it" do
      assert SessionStart.text() =~ @no_guide
    end
  end

  test "a GitHost that fails gives the line that names the guide" do
    start_supervised!(Fake)
    Fake.fail_files(:timeout)
    text = SessionStart.text()
    assert text =~ @no_guide
    assert text =~ "run_check_again"
  end

  describe "with a GitHost that does not answer" do
    setup do
      start_supervised!(Fake)
      BoardActions.use_git_host(Fake)
      :ok
    end

    test "a read that raises gives the line that names the guide" do
      stub(Fake, :file, fn _repo, _branch, _path -> raise "Gitea does not answer" end)
      assert SessionStart.text() =~ @no_guide
    end

    test "a read that exits gives the line that names the guide" do
      stub(Fake, :file, fn _repo, _branch, _path -> exit(:noproc) end)
      assert SessionStart.text() =~ @no_guide
    end

    test "a read that does not answer in time gives the line that names the guide" do
      stub(Fake, :file, fn _repo, _branch, _path -> Process.sleep(:infinity) end)
      assert SessionStart.text() =~ @no_guide
    end
  end

  test "the reminder is the text of priv/prompts/tech_lead/reminder.md" do
    assert SessionStart.reminder() ==
             String.trim(File.read!("priv/prompts/tech_lead/reminder.md"))
  end
end
