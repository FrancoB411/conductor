defmodule Conductor.Inputs.SessionStartTest do
  # dendral/conductor#310: the start text of a TechLead session holds the communication style guide of dendral/guides,
  # read through the GitHost, and stays under 9,500 characters, a margin under the hook limit of 10,000. When the
  # GitHost gives no guide, or a guide too long, one line that names the guide takes its place.
  # dendral/conductor#81: the TechLead's text names its newest hand-off, and an Engineer's text and a subagent's text
  # keep the same limit and the same fallback.
  # dendral/conductor#362: no prompt of the TechLead tells it to restart before its context runs out, and the tool
  # `restart_tech_lead` is for a change of model or tool, a stuck session, or the Owner's word.
  # Not async: the tests name the GitHost Adapter and the hand-off folder in the app's config.
  use ExUnit.Case, async: false
  use Mimic

  alias Conductor.Adapters.AISession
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

    test "the Engineer's text and the subagent's text give the line when the guide is too long" do
      Twin.commit_file("guides", "communication-style-guide.md", String.duplicate("x", 9_500))

      for text <- [SessionStart.engineer("conductor#81"), SessionStart.subagent()] do
        assert text =~ @no_guide
        refute text =~ "xxxx"
        assert String.length(text) < 9_500
      end

      assert SessionStart.engineer("conductor#81") =~ AISession.first_prompt("conductor#81")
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

  describe "with a hand-off folder" do
    @describetag :tmp_dir

    setup %{tmp_dir: tmp} do
      start_supervised!(Fake)
      BoardActions.use_git_host(Fake)
      folder = Application.get_env(:conductor, :tech_lead_handoffs)
      on_exit(fn -> Application.put_env(:conductor, :tech_lead_handoffs, folder) end)
      Application.put_env(:conductor, :tech_lead_handoffs, tmp)
      :ok
    end

    test "the TechLead's text names the hand-off that restart_tech_lead names", %{tmp_dir: tmp} do
      for {name, day} <- [{"b.md", 1}, {"a.md", 2}] do
        path = Path.join(tmp, name)
        File.write!(path, "The hand-off.")
        File.touch!(path, {{2026, 12, day}, {9, 0, 0}})
      end

      assert AISession.newest_handoff() == Path.join(tmp, "a.md")
      assert SessionStart.text() =~ "Your newest hand-off: `#{Path.join(tmp, "a.md")}`."
      assert SessionStart.text() =~ "Call `to_do` first"
    end

    test "an empty folder gives the line that says it holds no hand-off" do
      assert SessionStart.text() =~
               "Your newest hand-off: none, as your hand-off folder holds no file yet."
    end
  end

  test "the reminder is the text of priv/prompts/tech_lead/reminder.md" do
    assert SessionStart.reminder() ==
             String.trim(File.read!("priv/prompts/tech_lead/reminder.md"))
  end

  test "no prompt of the TechLead tells it to restart before its context runs out" do
    prompts = Path.wildcard("priv/prompts/tech_lead/*.md")
    assert "priv/prompts/tech_lead/session_start.md" in prompts

    for path <- prompts, do: refute(File.read!(path) =~ "Before your context runs out", path)
  end

  test "the tool restart_tech_lead is for a change of model or tool, after a hand-off" do
    text = SessionStart.tool("restart_tech_lead")
    assert text =~ "a change of model or tool"
    assert text =~ "Write your hand-off"
    refute text =~ "context runs out"
  end
end
