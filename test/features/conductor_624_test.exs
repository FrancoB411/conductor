defmodule Conductor.Features.Conductor624Test do
  # dendral/conductor#624: Conductor copies each skill of dendral/guides at master into each session at its start. The
  # steps run the real Claude Code module with its stand-ins (test/support/claude_code_test_setup.ex), and read
  # dendral/guides through the real Gitea Adapter from the Gitea twin.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the Engineer and the GitHost in the app's config, and puts the stand-ins first on the
  # PATH of the whole VM.
  use Cabbage.Feature, async: false, file: "conductor-624.feature"

  import ExUnit.CaptureLog

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions

  @moduletag :tmp_dir

  @path "skills/user-centered-audit/SKILL.md"
  @skill "---\nname: user-centered-audit\n---\nStart from the user.\n"

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    setup = TestSetup.setup(tmp)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    Twin.commit_file("guides", "README.md", "# Guides\n")
    # The skills folder of the TechLead is beside the Claude login of Conductor's user.
    {:ok, Map.put(setup, :skills, Path.join(Path.dirname(setup.login), "skills"))}
  end

  # Scenario: A new Engineer gets each skill

  defgiven ~r/^dendral\/guides holds the skill user-centered-audit at master\z/, _, _ do
    Twin.commit_file("guides", @path, @skill)
    :ok
  end

  defwhen ~r/^Conductor starts the Engineer of a Card\z/, _, %{card: card} do
    log = capture_log(fn -> assert AISession.start(card, [], nil) == :ok end)
    assert AISession.running?(card)
    {:ok, %{log: log}}
  end

  defthen ~r/^the Card's Linux user holds the file (?<file>\S+) in its home\z/,
          %{file: file},
          %{home: home, card: card, sudo_log: sudo_log} do
    copy = Path.join(home, file)
    assert File.regular?(copy)

    # The Card's own Linux user wrote the file.
    user = "-u card-" <> String.replace(card, "#", "-") <> " "
    skill = copy |> Path.dirname() |> Path.basename()
    writes = sudo_log |> File.read!() |> String.split("\n") |> Enum.filter(&(&1 =~ skill))
    assert writes != [] and Enum.all?(writes, &(&1 =~ user))
    {:ok, %{copy: copy}}
  end

  defthen ~r/^the file matches the file of dendral\/guides at master\z/, _, %{copy: copy} do
    assert File.read!(copy) == Twin.file("guides", "master", @path)
  end

  # Scenario: The TechLead gets a changed skill at its next start

  defgiven ~r/^the Owner changed the skill user-centered-audit in dendral\/guides\z/,
           _,
           %{skills: skills, sessions: sessions} do
    Twin.commit_file("guides", @path, @skill)
    start_tech_lead(sessions)
    copy = Path.join(skills, "user-centered-audit/SKILL.md")
    assert File.read!(copy) == @skill
    Twin.commit_file("guides", @path, @skill <> "Walk the whole lifecycle.\n")
    {:ok, %{copy: copy}}
  end

  defwhen ~r/^Conductor starts the TechLead\z/, _, %{sessions: sessions} do
    start_tech_lead(sessions)
    :ok
  end

  defthen ~r/^the TechLead's skills folder holds the changed text\z/, _, %{copy: copy} do
    assert File.read!(copy) == @skill <> "Walk the whole lifecycle.\n"
  end

  # Scenario: A removed skill leaves the session

  defgiven ~r/^Conductor wrote the skill old-audit into the TechLead's skills folder\z/,
           _,
           %{skills: skills, sessions: sessions} do
    Twin.commit_file("guides", "skills/old-audit/SKILL.md", "Old.\n")
    start_tech_lead(sessions)
    assert File.read!(Path.join(skills, "old-audit/SKILL.md")) == "Old.\n"
    :ok
  end

  defgiven ~r/^dendral\/guides no longer holds old-audit\z/, _, _ do
    # A new test org: its dendral/guides holds the README and no skill.
    Twin.new_org()
    Twin.commit_file("guides", "README.md", "# Guides\n")
    :ok
  end

  defthen ~r/^the skills folder no longer holds old-audit\z/, _, %{skills: skills} do
    assert File.ls!(skills) == []
  end

  # Scenario: A skill that Conductor did not write stays

  defgiven ~r/^the TechLead's skills folder holds a skill that Conductor did not write\z/,
           _,
           %{skills: skills} do
    own = Path.join(skills, "own-skill")
    File.mkdir_p!(own)
    File.write!(Path.join(own, "SKILL.md"), "Mine.\n")
    {:ok, %{own: own}}
  end

  defthen ~r/^that skill stays as it was\z/, _, %{own: own} do
    assert File.ls!(own) == ["SKILL.md"]
    assert File.read!(Path.join(own, "SKILL.md")) == "Mine.\n"
  end

  # Scenario: The start goes on when the GitHost does not answer

  defgiven ~r/^the GitHost does not answer the read of dendral\/guides\z/,
           _,
           %{card: card, home: home, sessions: sessions} do
    # An earlier start gave the Engineer the skill; then its session ended.
    Twin.commit_file("guides", @path, @skill)
    assert AISession.start(card, [], nil) == :ok
    File.write!(sessions, "")
    Twin.commit_file("guides", @path, "Changed.\n")
    Twin.fail("guides#1", :archive, 500)
    {:ok, %{copy: Path.join(home, ".claude/skills/user-centered-audit/SKILL.md")}}
  end

  defthen ~r/^the Engineer starts with the skills that it held before\z/, _, %{copy: copy} do
    assert File.read!(copy) == @skill
  end

  defthen ~r/^the server log names the failed read\z/, _, %{log: log, card: card} do
    assert log =~ "could not read dendral/guides at master for the skills of \"#{card}\""
  end

  # Conductor starts the TechLead when no session of it runs: an earlier session of the scenario ended.
  defp start_tech_lead(sessions) do
    File.write!(sessions, "")
    assert AISession.start_tech_lead() == :ok
  end
end
