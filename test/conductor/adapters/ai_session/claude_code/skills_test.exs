defmodule Conductor.Adapters.AISession.ClaudeCode.SkillsTest do
  @moduledoc """
  The copy of the skills of dendral/guides into a session (lib/conductor/adapters/ai_session/claude_code/skills.ex,
  conductor#624): Conductor changes and removes only a skill that it wrote, and writes nothing for a current one. The
  Gitea twin holds dendral/guides. The TechLead's skills folder is in the temporary folder of the test.
  """

  # Not async: the test changes the config of the Claude Code module and the GitHost of the app.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.Skills
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} do
    config = Application.fetch_env!(:conductor, ClaudeCode)
    login = Path.join(tmp, "claude/login.json")
    Application.put_env(:conductor, ClaudeCode, Keyword.put(config, :claude_login, login))
    on_exit(fn -> Application.put_env(:conductor, ClaudeCode, config) end)

    BoardActions.use_git_host(Gitea)
    new_guides()
    %{folder: Path.join(tmp, "claude/skills")}
  end

  test "zero: dendral/guides with no skill makes no folder", %{folder: folder} do
    assert Skills.write(:tech_lead) == :ok
    refute File.exists?(folder)
  end

  test "many: each file of each skill, a file in a folder too, and nothing else of dendral/guides",
       %{folder: folder} do
    commit("audit/SKILL.md", "Audit.\n")
    commit("audit/references/steps.md", "Steps.\n")
    commit("review/SKILL.md", "Review.\n")
    # A folder with no SKILL.md is no skill, and a file right under skills/ is in no skill.
    commit("notes/draft.md", "Draft.\n")
    commit("README.md", "The skills.\n")

    assert Skills.write(:tech_lead) == :ok
    assert Enum.sort(File.ls!(folder)) == ["audit", "review"]
    assert read(folder, "audit/SKILL.md") == "Audit.\n"
    assert read(folder, "audit/references/steps.md") == "Steps.\n"
    assert read(folder, "review/SKILL.md") == "Review.\n"
  end

  test "the marker names the commit of the skill", %{folder: folder} do
    commit("audit/SKILL.md", "Audit.\n")
    assert Skills.write(:tech_lead) == :ok
    commit = Twin.branch("guides", "master")["skills/audit/SKILL.md"].commit
    assert read(folder, "audit/.conductor-skill") =~ ~r/\A#{commit} [0-9a-f]{64}\n\z/
  end

  test "a marker of master writes no file", %{folder: folder} do
    commit("audit/SKILL.md", "Audit.\n")
    assert Skills.write(:tech_lead) == :ok
    # A hand edit shows a write: a second copy would put the text of dendral/guides back.
    File.write!(Path.join(folder, "audit/SKILL.md"), "edited\n")
    marker = File.stat!(Path.join(folder, "audit/.conductor-skill"))

    # A commit of dendral/guides that changes no skill changes nothing either.
    Twin.commit_file("guides", "README.md", "# Guides, changed\n")
    assert Skills.write(:tech_lead) == :ok
    assert read(folder, "audit/SKILL.md") == "edited\n"
    assert File.stat!(Path.join(folder, "audit/.conductor-skill")).inode == marker.inode
  end

  test "a change of a file beside SKILL.md writes the skill again, with no file that left it",
       %{folder: folder} do
    commit("audit/SKILL.md", "Audit.\n")
    commit("audit/old.md", "Old.\n")
    assert Skills.write(:tech_lead) == :ok

    new_guides()
    commit("audit/SKILL.md", "Audit.\n")
    commit("audit/new.md", "New.\n")
    assert Skills.write(:tech_lead) == :ok

    assert Enum.sort(File.ls!(Path.join(folder, "audit"))) == [
             ".conductor-skill",
             "SKILL.md",
             "new.md"
           ]
  end

  test "a skill that dendral/guides removed goes, and a folder with no marker stays as it was",
       %{folder: folder} do
    commit("audit/SKILL.md", "Audit.\n")
    assert Skills.write(:tech_lead) == :ok
    own(folder, "own-skill")

    new_guides()
    assert Skills.write(:tech_lead) == :ok
    assert File.ls!(folder) == ["own-skill"]
    assert read(folder, "own-skill/SKILL.md") == "Mine.\n"
  end

  test "a folder with no marker stays as it was when dendral/guides holds a skill of its name",
       %{folder: folder} do
    own(folder, "audit")
    commit("audit/SKILL.md", "Audit.\n")
    assert Skills.write(:tech_lead) == :ok
    assert File.ls!(Path.join(folder, "audit")) == ["SKILL.md"]
    assert read(folder, "audit/SKILL.md") == "Mine.\n"
  end

  test "a folder whose name starts with a dot and that holds no marker stays as it was too",
       %{folder: folder} do
    own(folder, ".audit")
    commit(".audit/SKILL.md", "Audit.\n")
    assert Skills.write(:tech_lead) == :ok
    assert File.ls!(Path.join(folder, ".audit")) == ["SKILL.md"]
    assert read(folder, ".audit/SKILL.md") == "Mine.\n"
  end

  test "the next copy removes the part of a write that stopped halfway, and writes the skill",
       %{folder: folder} do
    commit("audit/SKILL.md", "Audit.\n")
    half = Path.join(folder, ".conductor-new-audit")
    File.mkdir_p!(half)
    File.write!(Path.join(half, ".conductor-skill"), "abc def\n")
    File.write!(Path.join(half, "left.md"), "half")

    assert Skills.write(:tech_lead) == :ok
    assert File.ls!(folder) == ["audit"]
    assert Enum.sort(File.ls!(Path.join(folder, "audit"))) == [".conductor-skill", "SKILL.md"]
    assert read(folder, "audit/SKILL.md") == "Audit.\n"
  end

  test "a failed write of a changed skill keeps the older copy", %{folder: folder} do
    commit("audit/SKILL.md", "Audit.\n")
    assert Skills.write(:tech_lead) == :ok
    commit("audit/SKILL.md", "Changed.\n")
    # A file at the path of the new folder stops the write.
    File.write!(Path.join(folder, ".conductor-new-audit"), "")
    assert one_warning() =~ "could not write the skills of :tech_lead"
    assert read(folder, "audit/SKILL.md") == "Audit.\n"
  end

  test "a failed read keeps each skill and logs one warning: an error, no answer, and an empty archive",
       %{folder: folder} do
    commit("audit/SKILL.md", "Audit.\n")
    assert Skills.write(:tech_lead) == :ok

    Twin.fail("guides#1", :archive, 500)
    assert one_warning() =~ "could not read dendral/guides at master for the skills of :tech_lead"

    # Nothing listens on port 9, so the Gitea Adapter raises.
    gitea = Application.fetch_env!(:conductor, Gitea)
    on_exit(fn -> Application.put_env(:conductor, Gitea, gitea) end)

    # The test route of the twin takes each request to the twin, so this read uses Req's own adapter.
    down = Keyword.merge(gitea, url: "http://127.0.0.1:9", req_options: [])
    Application.put_env(:conductor, Gitea, down)
    assert one_warning() =~ "could not read dendral/guides"
    Application.put_env(:conductor, Gitea, gitea)

    # A new test org, whose dendral/guides holds no file at all.
    Twin.new_org()
    assert one_warning() =~ "the archive holds no file"

    assert read(folder, "audit/SKILL.md") == "Audit.\n"
  end

  test "a failed read of the commit keeps the older copy of the skill", %{folder: folder} do
    commit("audit/SKILL.md", "Audit.\n")
    assert Skills.write(:tech_lead) == :ok
    commit("audit/SKILL.md", "Changed.\n")
    Twin.fail("guides#1", :contents, 500)
    assert one_warning() =~ "could not read dendral/guides"
    assert read(folder, "audit/SKILL.md") == "Audit.\n"
  end

  test "a failed write logs one warning, and the start goes on", %{folder: folder} do
    commit("audit/SKILL.md", "Audit.\n")
    # A file at the path of the skills folder stops each write.
    File.mkdir_p!(Path.dirname(folder))
    File.write!(folder, "")
    assert one_warning() =~ "could not write the skills of :tech_lead"
  end

  test "an Engineer's skills are in the home of its Card's Linux user", %{tmp_dir: tmp} do
    homes = TestSetup.card_users(tmp)
    home = TestSetup.card_home(homes, "conductor#8")
    commit("audit/SKILL.md", "Audit.\n")
    assert Skills.write("conductor#8") == :ok
    assert read(home, ".claude/skills/audit/SKILL.md") == "Audit.\n"

    new_guides()
    assert Skills.write("conductor#8") == :ok
    assert File.ls!(Path.join(home, ".claude/skills")) == []
  end

  # A new test org, whose dendral/guides holds a README and no skill.
  defp new_guides do
    Twin.new_org()
    Twin.commit_file("guides", "README.md", "# Guides\n")
  end

  defp commit(path, text), do: Twin.commit_file("guides", "skills/" <> path, text)

  defp own(folder, name) do
    File.mkdir_p!(Path.join(folder, name))
    File.write!(Path.join([folder, name, "SKILL.md"]), "Mine.\n")
  end

  defp read(folder, file), do: File.read!(Path.join(folder, file))

  # The one warning of a copy that fails; the copy still answers :ok.
  defp one_warning do
    log = capture_log(fn -> assert Skills.write(:tech_lead) == :ok end)
    assert length(String.split(log, "[warning]")) == 2
    log
  end
end
