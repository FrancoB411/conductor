defmodule Conductor.Features.Conductor539Test do
  # dendral/conductor#539: a TechLead reply that proposes a fix ends with its Checked line, so the Owner reads the
  # answer first. The Stop scan reads the last non-blank line of the reply as the Checked line, and checks each quote
  # at its line of the file at master, as before.
  #
  # The steps run the real Stop hook: the ClaudeCode Adapter writes the settings of the TechLead's session, and each
  # step runs the hook command of those settings, as Claude Code runs it, with the hook input on stdin. The hook calls
  # a real server of the Endpoint on a free port (test/support/hook_server.ex). Each GitHost read goes to the Gitea
  # twin (test/support/adapters/git_host/gitea/twin.ex) through the real Gitea Adapter.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps change the app's config, and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-539.feature"

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Test.HookServer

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
    Twin.commit_file("conductor", "lib/conductor/core/reply_scan.ex", @reply_scan)

    tmp = Path.join(System.tmp_dir!(), "conductor-539-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    config = Application.fetch_env!(:conductor, ClaudeCode)

    on_exit(fn ->
      Application.put_env(:conductor, ClaudeCode, config)
      File.rm_rf!(tmp)
    end)

    server = start_supervised!(HookServer)

    # The hook gives up after the test's give-up time, not a live session's 2 s (conductor#445).
    tech_lead =
      TestSetup.tech_lead_hooks(
        tmp,
        HookServer.url(server),
        HookServer.hook_secs(),
        fn -> ClaudeCode.write_settings(:tech_lead, [], []) end
      )

    {:ok, %{tech_lead: tech_lead}}
  end

  # Scenario: The Checked line is the last line

  defgiven ~r/^a TechLead reply that proposes a fix and ends with a Checked line whose quotes are at their lines on master\z/,
           _,
           _state do
    assert line(88) =~ "defp reply_rules"
    checked = ~s(Checked: conductor/lib/conductor/core/reply_scan.ex:88 "defp reply_rules")
    {:ok, %{reply: @proposal <> "\n\n" <> checked <> "\n"}}
  end

  # Scenario: The Checked line is missing

  defgiven ~r/^a TechLead reply that proposes a fix and has no Checked line at its end\z/,
           _,
           _state do
    checked = ~s(Checked: conductor/lib/conductor/core/reply_scan.ex:88 "defp reply_rules")
    # No Checked line at all, and a Checked line first, as before conductor#539.
    {:ok, %{replies: [@proposal, checked <> "\n\n" <> @proposal]}}
  end

  # Scenario: A quote is wrong

  defgiven ~r/^a TechLead reply whose last-line Checked item quotes text that is not at its line on master\z/,
           _,
           _state do
    refute line(87) =~ "defp reply_rules"
    checked = ~s(Checked: conductor/lib/conductor/core/reply_scan.ex:87 "defp reply_rules")
    {:ok, %{reply: @proposal <> "\n\n" <> checked}}
  end

  defwhen ~r/^the Stop hook scans the reply\z/, _, %{tech_lead: tech_lead} = state do
    replies = Map.get_lazy(state, :replies, fn -> [state.reply] end)
    {:ok, %{hooks: Enum.map(replies, &stop(tech_lead, &1))}}
  end

  defthen ~r/^the scan passes\z/, _, %{hooks: hooks} do
    for hook <- hooks, do: assert(hook == {"", 0})
  end

  defthen ~r/^the scan refuses it and says to end the reply with a Checked line\z/,
          _,
          %{hooks: hooks} do
    for hook <- hooks, do: assert(refused(hook) =~ "does not end with a Checked line")
  end

  defthen ~r/^the scan refuses it, as today\z/, _, %{hooks: hooks} do
    for hook <- hooks do
      reason = refused(hook)
      assert reason =~ ~s(conductor/lib/conductor/core/reply_scan.ex:87 "defp reply_rules")
      assert reason =~ "line 87"
    end
  end

  # Line `number` of the stand-in file at master of conductor.
  defp line(number),
    do:
      Twin.file("conductor", "master", "lib/conductor/core/reply_scan.ex")
      |> String.split("\n")
      |> Enum.at(number - 1)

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
end
