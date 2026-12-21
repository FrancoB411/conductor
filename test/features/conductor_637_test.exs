defmodule Conductor.Features.Conductor637Test do
  # dendral/conductor#637: AGENTS.md tells an agent that the system unit `conductor` starts Conductor, and that the
  # command `conductor` starts, stops and reads it. Card conductor#622 deleted the user unit, `make boot-on` and
  # `make boot-off`. The test reads the section of AGENTS.md, then greps the whole file for each deleted part.
  # The code review keeps the words: the test checks only the names.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-637.feature"

  @heading "## When the workstation restarts"

  # Scenario: An agent reads how Conductor restarts

  defgiven ~r/^card conductor#622 merged\z/, _, _ctx do
    # conductor#622 installs the unit and the command from these files.
    assert File.exists?("priv/systemd/conductor.service")
    assert File.exists?("scripts/conductor")
    {:ok, %{agents: File.read!("AGENTS.md")}}
  end

  defwhen ~r/^an agent reads the section "When the workstation restarts" of AGENTS\.md\z/, _, %{
    agents: agents
  } do
    [_, rest] = String.split(agents, @heading <> "\n", parts: 2)
    [section | _] = String.split(rest, ~r/^## /m, parts: 2)
    {:ok, %{section: section}}
  end

  defthen ~r/^it names the unit conductor and the commands conductor start, conductor stop and conductor status\z/,
          _,
          %{section: section} do
    assert section =~ "unit `conductor`"

    for command <- ["conductor start", "conductor stop", "conductor status"] do
      assert section =~ "`#{command}`"
    end

    assert section =~ "(guides/start.md)"
    :ok
  end

  defthen ~r/^it names no user unit, no make boot-off and no systemctl --user\z/, _, %{
    agents: agents
  } do
    for gone <- ["user unit", "boot-off", "boot-on", "systemctl --user"] do
      refute agents =~ gone, "AGENTS.md still names #{gone}"
    end

    :ok
  end
end
