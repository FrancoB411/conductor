defmodule Conductor.Features.Conductor595Test do
  # dendral/conductor#595: each session gets three guide parts of dendral/guides in its start text, at each start and
  # after each /clear and compaction: the communication style guide, the ubiquitous language guide, and the section
  # "Know the Why First" of how-we-work.md. One line after them links Conductor's own term list.
  #
  # The steps run the real Claude Code sessions with their stand-ins (test/support/claude_code_test_setup.ex), and the
  # real hooks of their settings, as Claude Code runs them, with the hook input on stdin, against a real server of the
  # Endpoint (test/support/hook_server.ex). The test GitHost gives stand-ins of the guides: Conductor keeps no copy of a
  # shared guide (test/support/shared_guides.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps change the app's config, put the stand-ins first on the PATH of the whole VM, and the
  # StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-595.feature"

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.Place
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Test.HookServer
  alias Conductor.Tokens

  @moduletag :tmp_dir

  # Stand-ins of the guides, each longer than the guide at master on Sat 2026-12-19, so the size step keeps a margin
  # for their growth: communication-style-guide.md held 3,995 characters, ubiquitous-language.md 1,459, and the
  # section "Know the Why First" of how-we-work.md 453.
  @style String.pad_trailing(
           "# Communication Style Guide\n\nWrite so that a reader grasps the point fast.\n",
           4_300,
           "Push detail down. "
         )
  @terms String.pad_trailing(
           "# The Ubiquitous Language\n\n## Rules\n\n1. **Use one word for each concept.**\n",
           1_700,
           "Name the Actor. "
         )
  @why String.pad_trailing(
         "## Know the Why First, and Use It to Measure the How\n\nThe why comes first.\n",
         600,
         "Measure the how. "
       )
  @how_we_work "# How We Work\n\nThe steps of the work.\n\n" <>
                 @why <> "\n\n## 1. The Order of Work\n\nAsk the reuse questions in order.\n"

  @term_list "https://git.dendral.net/dendral/conductor/src/branch/master/guides/ubiquitous-language.md"
  @files ~w(communication-style-guide.md ubiquitous-language.md how-we-work.md)

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    start_supervised!(Fake)
    TestSetup.setup(tmp)
    :ok = Fake.put_file("guides", "communication-style-guide.md", @style)
    :ok = Fake.put_file("guides", "ubiquitous-language.md", @terms)
    :ok = Fake.put_file("guides", "how-we-work.md", @how_we_work)
    server = start_supervised!(HookServer)
    config = Application.fetch_env!(:conductor, ClaudeCode)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.put(config, :api_urls, [HookServer.url(server)])
    )

    {:ok, %{tech_lead: tech_lead()}}
  end

  # Scenario: The TechLead gets the guides after a /clear

  defgiven ~r/^the Owner types \/clear in the TechLead's session\z/, _, _state do
    {:ok, %{source: "clear"}}
  end

  defwhen ~r/^Conductor gives the TechLead its start text\z/, _, %{
    tech_lead: tech_lead,
    source: source
  } do
    {:ok, %{text: start(tech_lead, source)}}
  end

  defthen ~r/^the start text holds the communication style guide\z/, _, %{text: text} do
    assert text =~ String.trim(@style)
  end

  defthen ~r/^the start text holds the rules of the ubiquitous language\z/, _, %{text: text} do
    assert text =~ String.trim(@terms)
  end

  defthen ~r/^the start text holds the section "Know the Why First"\z/, _, %{text: text} do
    assert text =~ String.trim(@why)
    refute text =~ "The Order of Work"
  end

  defthen ~r/^the start text links Conductor's term list\z/, _, %{text: text} do
    assert text =~ @term_list
  end

  # Scenario: The TechLead gets the guides after an auto compaction

  defgiven ~r/^Claude Code compacts the TechLead's context on its own\z/, _, %{
    tech_lead: tech_lead
  } do
    {:ok, %{cleared: start(tech_lead, "clear")}}
  end

  defwhen ~r/^Claude Code sends the SessionStart hook with the source "compact"\z/, _, %{
    tech_lead: tech_lead
  } do
    {:ok, %{text: start(tech_lead, "compact")}}
  end

  defthen ~r/^Conductor gives the TechLead the same start text as after a \/clear\z/, _, %{
    text: text,
    cleared: cleared
  } do
    assert text == cleared
    assert text =~ String.trim(@why)
  end

  # Scenario: The start text stays under the hook limit

  defgiven ~r/^the guides at master of dendral\/guides\z/, _, _state do
    assert {:ok, %{text: @how_we_work}} = Fake.file("guides", "master", "how-we-work.md")
    :ok
  end

  defwhen ~r/^Conductor makes the start text of the TechLead\z/, _, %{tech_lead: tech_lead} do
    {:ok, %{text: start(tech_lead, "startup")}}
  end

  defthen ~r/^the start text has fewer than 9,500 characters\z/, _, %{text: text} do
    assert String.length(text) < 9_500
  end

  defthen ~r/^the start text holds the three guide parts\z/, _, %{text: text} do
    assert_parts(text)
  end

  # Scenario: A subagent gets the same guides

  defgiven ~r/^the TechLead starts a subagent\z/, _, _state do
    {:ok, %{input: %{"agent_id" => "a1", "agent_type" => "Explore", "session_id" => "s1"}}}
  end

  defwhen ~r/^Conductor gives the subagent its start text\z/, _, %{
    tech_lead: tech_lead,
    input: input
  } do
    {out, 0} = HookServer.run_hook(tech_lead, input, "SubagentStart")

    assert %{
             "hookSpecificOutput" => %{
               "hookEventName" => "SubagentStart",
               "additionalContext" => text
             }
           } = Jason.decode!(out)

    {:ok, %{text: text}}
  end

  # Scenario: Gitea does not answer

  defgiven ~r/^the GitHost gives no answer for a guide\z/, _, _state do
    Fake.fail_files(:timeout)
    :ok
  end

  defthen ~r/^the start text names each of the three guide files to read\z/, _, %{text: text} do
    for file <- @files, do: assert(text =~ "`#{file}`")
    assert text =~ "know-the-why-first-and-use-it-to-measure-the-how"
    refute text =~ "Push detail down."
    assert text =~ @term_list
  end

  defp assert_parts(text) do
    for part <- [@style, @terms, @why], do: assert(text =~ String.trim(part))
    assert text =~ @term_list
  end

  # The TechLead's session: its settings, as the ClaudeCode Adapter writes them, and its folder.
  defp tech_lead do
    :ok = Tokens.write_tech_lead()
    :ok = ClaudeCode.write_settings(:tech_lead, [], [])
    dir = Place.dir(:tech_lead)
    settings = dir |> Path.join(".claude/settings.local.json") |> File.read!() |> Jason.decode!()
    %{settings: settings, dir: dir}
  end

  defp start(session, source), do: HookServer.start_text(session, source)
end
