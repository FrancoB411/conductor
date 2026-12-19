defmodule Conductor.Inputs.SessionStartTest do
  # dendral/conductor#310: the start text of a TechLead session holds the communication style guide of dendral/guides,
  # read through the GitHost, and stays under 9,500 characters, a margin under the hook limit of 10,000. When the
  # GitHost gives no guide, or a guide too long, one line that names the guide takes its place.
  # dendral/conductor#81: the TechLead's text names its newest hand-off, and an Engineer's text and a subagent's text
  # keep the same limit and the same fallback.
  # dendral/conductor#595: each start text holds three guide parts of dendral/guides, the communication style guide, the
  # ubiquitous language guide and the section "Know the Why First" of how-we-work.md, then the line that links
  # Conductor's term list, and stays under 9,500 characters. A part that the GitHost does not give becomes the line that
  # names its file; reads that fail or a text too long give the line that names the three files.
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

  @no_guide "Conductor could not give you the guides at this start."
  @term_list "https://git.dendral.net/dendral/conductor/src/branch/master/guides/ubiquitous-language.md"
  @files ~w(communication-style-guide.md ubiquitous-language.md how-we-work.md)

  # Stand-ins of the guides, each longer than the guide at master on Sat 2026-12-19 (3,995, 1,459 and 453 characters),
  # so the size test keeps a margin for their growth. Conductor keeps no copy of a shared guide.
  @style String.duplicate("Lead with the main point. ", 166)
  @terms String.duplicate("Use one word for each concept. ", 55)
  @why "## Know the Why First, and Use It to Measure the How\n\n" <>
         String.duplicate("Measure the how by the why. ", 20)
  @how_we_work "# How We Work\n\nThe steps.\n\n" <>
                 @why <> "\n\n## 1. The Order of Work\n\nAsk in order.\n"

  defp commit_guides do
    Twin.commit_file("guides", "communication-style-guide.md", @style)
    Twin.commit_file("guides", "ubiquitous-language.md", @terms)
    Twin.commit_file("guides", "how-we-work.md", @how_we_work)
  end

  # The start texts of the TechLead, of an Engineer and of a subagent.
  defp texts,
    do: [SessionStart.text(), SessionStart.engineer("conductor#81"), SessionStart.subagent()]

  defp assert_files_named(text) do
    for file <- @files, do: assert(text =~ "`#{file}`")
    assert text =~ "`#know-the-why-first-and-use-it-to-measure-the-how`"
    assert text =~ @term_list
  end

  describe "with the guide on the Gitea twin" do
    setup do
      Twin.new_org()
      BoardActions.use_git_host(Gitea)
    end

    test "each start text holds the three guide parts and the term list, under 9,500 characters" do
      commit_guides()

      for text <- texts() do
        for part <- [@style, @terms, @why], do: assert(text =~ String.trim(part))
        refute text =~ "The Order of Work"
        assert text =~ @term_list
        assert String.length(text) < 9_500
      end
    end

    test "a guide that makes the text reach 9,500 characters gives the line that names the three files" do
      commit_guides()
      Twin.commit_file("guides", "communication-style-guide.md", String.duplicate("x", 9_500))

      for text <- texts() do
        assert text =~ @no_guide
        assert_files_named(text)
        refute text =~ "xxxx"
        refute text =~ "Measure the how"
        assert String.length(text) < 9_500
      end

      assert SessionStart.engineer("conductor#81") =~ AISession.first_prompt("conductor#81")
    end

    test "a part that the repo lacks gives the line that names its file, and the other parts stay" do
      Twin.commit_file("guides", "communication-style-guide.md", @style)
      Twin.commit_file("guides", "how-we-work.md", "# How We Work\n\nNo section of the why.\n")
      text = SessionStart.text()
      assert text =~ String.trim(@style)
      assert text =~ "Conductor could not give you `ubiquitous-language.md` at this start."

      assert text =~
               "Conductor could not give you the section `#know-the-why-first-and-use-it-to-measure-the-how` of " <>
                 "`how-we-work.md` at this start."
    end

    test "a repo with no guide gives the line that names each file" do
      text = SessionStart.text()

      for file <- @files,
          do: assert(text =~ "Conductor could not give you `#{file}`" or text =~ "of `#{file}`")

      assert text =~ @term_list
    end
  end

  test "a GitHost that fails gives the lines that name the three files" do
    start_supervised!(Fake)
    Fake.fail_files(:timeout)
    text = SessionStart.text()
    assert_files_named(text)
    refute text =~ "Lead with the main point."
    assert text =~ "run_check_again"
  end

  describe "with a GitHost that does not answer" do
    setup do
      start_supervised!(Fake)
      BoardActions.use_git_host(Fake)
      :ok
    end

    test "a read that raises gives the lines that name the three files" do
      stub(Fake, :file, fn _repo, _branch, _path -> raise "Gitea does not answer" end)
      assert_files_named(SessionStart.text())
    end

    test "a read that exits gives the lines that name the three files" do
      stub(Fake, :file, fn _repo, _branch, _path -> exit(:noproc) end)
      assert_files_named(SessionStart.text())
    end

    test "a read that does not answer in time gives the line that names the three files" do
      stub(Fake, :file, fn _repo, _branch, _path -> Process.sleep(:infinity) end)
      text = SessionStart.text()
      assert text =~ @no_guide
      assert_files_named(text)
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
