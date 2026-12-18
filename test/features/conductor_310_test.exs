defmodule Conductor.Features.Conductor310Test do
  # dendral/conductor#310: each TechLead session starts with the homework rule, then the communication style guide of
  # dendral/guides, then the Commands of its start text; each line of the Owner gets a reminder of the detail levels;
  # and the Stop scan refuses a TechLead proposal with no true `Checked:` line.
  #
  # The steps run the real hooks: the ClaudeCode Adapter writes the settings of the TechLead's session, and each step
  # runs the hook command of those settings, as Claude Code runs it, with the hook input on stdin. The hook calls a real
  # server of the Endpoint on a free port (test/support/hook_server.ex). Each GitHost read goes to the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex) through the real Gitea Adapter.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps change the app's config, and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-310.feature"

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.PromptSlots
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope
  alias Conductor.Test.HookServer

  # The first words of the homework rule in priv/prompts/tech_lead/session_start.md.
  @homework "Do your homework before you propose a fix."

  # A stand-in for communication-style-guide.md of dendral/guides: Conductor keeps no copy of a shared guide
  # (test/support/shared_guides.ex). It is 4,600 characters long: the guide held 4,154 on Mon 2026-12-07, so the size
  # step keeps a margin for its growth.
  @guide String.pad_trailing(
           "# Communication Style Guide\n\nWrite so that a reader grasps the point fast.\n",
           4_600,
           "Push detail down. "
         )

  # A stand-in for lib/conductor/core/reply_scan.ex at master of conductor: line 88 holds "defp reply_rules".
  @reply_scan Enum.map_join(1..87, "\n", &"  # line #{&1}") <>
                "\n  defp reply_rules(reply, allowed) do\n    {prose, code} = split(reply)\n  end\n"

  @proposal "I propose a fix: the scan reads each rule from one list, so a new rule needs one line."

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    Twin.commit_file("guides", "communication-style-guide.md", @guide)
    Twin.commit_file("conductor", "lib/conductor/core/reply_scan.ex", @reply_scan)

    tmp = Path.join(System.tmp_dir!(), "conductor-310-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    config = Application.fetch_env!(:conductor, ClaudeCode)

    on_exit(fn ->
      Application.put_env(:conductor, ClaudeCode, config)
      File.rm_rf!(tmp)
    end)

    server = start_supervised!(HookServer)

    # The hook gives up after the test's give-up time, not a live session's 2 s: a loaded runner can answer later
    # (conductor#445).
    tech_lead =
      TestSetup.tech_lead_hooks(
        tmp,
        HookServer.url(server),
        HookServer.hook_secs(),
        &write_settings/0
      )

    {:ok, %{tech_lead: tech_lead, tmp: tmp}}
  end

  # Scenario: The start text holds the homework rule, then the style guide

  defgiven ~r/^the homework rule in priv\/prompts\/tech_lead\/session_start.md and communication-style-guide.md at master of dendral\/guides\z/,
           _,
           _state do
    assert File.read!("priv/prompts/tech_lead/session_start.md") =~ @homework
    assert Twin.file("guides", "master", "communication-style-guide.md") == @guide
    :ok
  end

  defwhen ~r/^a TechLead session starts or is cleared\z/, _, %{tech_lead: tech_lead} do
    {:ok, %{start: [start(tech_lead, "startup"), start(tech_lead, "clear")]}}
  end

  defthen ~r/^its start text holds the homework rule first, then the style guide in full, then the Commands of the prompt\z/,
          _,
          %{start: texts} do
    for text <- texts do
      homework = position(text, @homework)
      guide = position(text, String.trim(@guide))
      commands = position(text, "run_check_again")
      assert homework == 0
      assert homework < guide and guide < commands
    end
  end

  defthen ~r/^the start text has fewer than 9,500 characters\z/, _, %{start: texts} do
    for text <- texts, do: assert(String.length(text) < 9_500)
  end

  # Scenario: An edit of the prompt file reaches the next start

  defgiven ~r/^the Owner changes the homework rule in priv\/prompts\/tech_lead\/session_start.md\z/,
           _,
           %{tmp: tmp} do
    folder = Path.join(tmp, "prompts")
    File.cp_r!("priv/prompts", folder)
    file = Path.join(folder, "tech_lead/session_start.md")
    rule = "Read two files of the repo before you propose a fix."
    File.write!(file, String.replace(File.read!(file), @homework, rule))
    {:ok, %{folder: folder, rule: rule}}
  end

  defwhen ~r/^the next TechLead session starts\z/, _, %{tech_lead: tech_lead, folder: folder} do
    {:ok, %{text: PromptSlots.with_folder(folder, fn -> start(tech_lead, "startup") end)}}
  end

  defthen ~r/^its start text holds the new rule\z/, _, %{text: text, rule: rule} do
    assert String.starts_with?(text, rule)
    refute text =~ @homework
  end

  # Scenario: Each line of the Owner gets the reminder

  defgiven ~r/^the reminder in priv\/prompts\/tech_lead\/reminder.md\z/, _, _state do
    reminder = String.trim(File.read!("priv/prompts/tech_lead/reminder.md"))
    assert String.length(reminder) in 200..400
    {:ok, %{reminder: reminder}}
  end

  defwhen ~r/^the Owner types a line in the TechLead's chat\z/, _, %{tech_lead: tech_lead} do
    line = "The tech lead may push the vault to master twice."

    hook =
      HookServer.run_hook(
        tech_lead,
        %{"prompt" => line, "session_id" => "s1", "cwd" => tech_lead.dir},
        "UserPromptSubmit"
      )

    {:ok, %{hook: hook}}
  end

  defthen ~r/^the UserPromptSubmit hook adds the reminder as context\z/, _, %{
    hook: {out, 0},
    reminder: reminder
  } do
    assert %{
             "hookSpecificOutput" => %{
               "hookEventName" => "UserPromptSubmit",
               "additionalContext" => ^reminder
             }
           } = Jason.decode!(out)
  end

  defthen ~r/^a line that names a grant still grants\z/, _, _state do
    {live, _late} = StateKeeper.live_grants(Scope.tech_lead_account(), StateKeeper.now())
    assert [%{rule: "push_master", count: 2}] = live
  end

  # Scenario: A proposal with a true Checked line passes

  defgiven ~r/^line 88 of lib\/conductor\/core\/reply_scan.ex at master of conductor holds "defp reply_rules"\z/,
           _,
           _state do
    lines =
      String.split(Twin.file("conductor", "master", "lib/conductor/core/reply_scan.ex"), "\n")

    assert Enum.at(lines, 87) =~ "defp reply_rules"
    :ok
  end

  defwhen ~r/^the TechLead ends a turn with a reply that starts "(?<checked>.+)" and proposes a fix\z/,
          %{checked: checked},
          %{tech_lead: tech_lead} do
    {:ok, %{hook: stop(tech_lead, checked <> "\n\n" <> @proposal)}}
  end

  defthen ~r/^the Stop scan lets the reply through\z/, _, %{hook: hook} do
    assert hook == {"", 0}
  end

  # Scenario: A quote that is not at its line is refused

  defgiven ~r/^line 87 of lib\/conductor\/core\/reply_scan.ex does not hold "defp reply_rules"\z/,
           _,
           _state do
    lines =
      String.split(Twin.file("conductor", "master", "lib/conductor/core/reply_scan.ex"), "\n")

    refute Enum.at(lines, 86) =~ "defp reply_rules"
    :ok
  end

  defwhen ~r/^the TechLead's proposal starts "(?<checked>.+)"\z/,
          %{checked: checked},
          %{tech_lead: tech_lead} do
    {:ok, %{hook: stop(tech_lead, checked <> "\n\n" <> @proposal)}}
  end

  defthen ~r/^the Stop scan refuses the reply and names the item\z/, _, %{hook: hook} do
    reason = refused(hook)
    assert reason =~ ~s(conductor/lib/conductor/core/reply_scan.ex:87 "defp reply_rules")
    assert reason =~ "line 87"
  end

  # Scenario: A proposal with no leading Checked line is refused

  defgiven ~r/^a TechLead reply that proposes a fix\z/, _, _state do
    {:ok, %{reply: @proposal}}
  end

  defwhen ~r/^its first line is not a Checked line, or its Checked line is at the end\z/,
          _,
          %{tech_lead: tech_lead, reply: reply} do
    checked = ~s(Checked: conductor/lib/conductor/core/reply_scan.ex:88 "defp reply_rules")
    {:ok, %{hooks: [stop(tech_lead, reply), stop(tech_lead, reply <> "\n\n" <> checked)]}}
  end

  defthen ~r/^the Stop scan refuses the reply\z/, _, %{hooks: hooks} do
    for hook <- hooks, do: assert(refused(hook) =~ "does not start with a Checked line")
  end

  # Scenario: A Checked item that is not a repo file is refused

  defgiven ~r/^a TechLead proposal that starts "(?<checked>.+)"\z/, %{checked: checked}, _state do
    {:ok, %{reply: checked <> "\n\n" <> @proposal}}
  end

  defwhen ~r/^the turn ends\z/, _, %{tech_lead: tech_lead, reply: reply} do
    {:ok, %{hook: stop(tech_lead, reply)}}
  end

  defthen ~r/^the Stop scan refuses the reply and says that each item names a file of a repo\z/,
          _,
          %{hook: hook} do
    reason = refused(hook)
    assert reason =~ ~s(handoff/2026-12-07-0939-tech-lead.md:3 "the next step")
    assert reason =~ "each item names a file of a repo"
  end

  # Scenario: A reply that proposes nothing needs no Checked line

  defgiven ~r/^a TechLead reply that answers a status question and proposes no fix\z/,
           _,
           _state do
    {:ok,
     %{
       reply:
         "The Engineer opened the pull request, and CI passed. The Card waits for your review in the Review column."
     }}
  end

  # The start text of a TechLead session: the context of the SessionStart hook, as Claude Code reads it.
  defp start(tech_lead, source) do
    input = %{"session_id" => "s-#{source}", "source" => source, "cwd" => tech_lead.dir}
    {out, status} = HookServer.run_hook(tech_lead, input, "SessionStart")
    # A hook that gives up prints nothing and exits 0: say so, not a decode error (conductor#445).
    assert status == 0
    assert out != "", "the SessionStart hook printed nothing: it gave up on the API"

    assert %{
             "hookSpecificOutput" => %{
               "hookEventName" => "SessionStart",
               "additionalContext" => text
             }
           } =
             Jason.decode!(out)

    text
  end

  # The hook input of Claude Code's Stop hook at the end of a turn with `reply`.
  defp stop(tech_lead, reply),
    do:
      HookServer.run_hook(
        tech_lead,
        %{"last_assistant_message" => reply, "stop_hook_active" => false, "cwd" => tech_lead.dir},
        "Stop"
      )

  defp refused({out, 0}) do
    assert %{"decision" => "block", "reason" => reason} = Jason.decode!(out)
    reason
  end

  defp position(text, part) do
    case :binary.match(text, part) do
      {at, _length} -> at
      :nomatch -> flunk("the start text does not hold #{inspect(String.slice(part, 0, 60))}")
    end
  end

  # The settings of the TechLead's session, written by the ClaudeCode Adapter.
  defp write_settings, do: ClaudeCode.write_settings(:tech_lead, [], [])
end
