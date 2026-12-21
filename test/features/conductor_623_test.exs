defmodule Conductor.Features.Conductor623Test do
  # dendral/conductor#623: Conductor gives each Card user the Gitea MCP header script of its own repo, and its tool
  # policy names tmux, not files and Zellij rules of Dendral-Platform. The first scenario runs the real Claude Code
  # Engineer and its stand-ins (test/support/claude_code_test_setup.ex), with homes in a temporary folder.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the first scenario names the Engineer in the app's config, puts the stand-ins first on the PATH of the
  # whole VM, and the StateKeeper and the test GitHost are named processes.
  use Cabbage.Feature, async: false, file: "conductor-623.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]

  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Authorizer
  alias Conductor.DendralPlatformPaths
  alias Conductor.Scope

  @moduletag :tmp_dir

  @script "priv/adapters/shell/gitea-mcp-headers.sh"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, %{tmp: tags.tmp_dir}}
  end

  # Scenario: An Engineer gets the Gitea MCP header script from Conductor

  # Conductor's own ~/.claude.json names the header script of the Gitea MCP server at a path that no Card user has.
  defgiven ~r/^the workstation has no clone of Dendral-Platform\z/, _, %{tmp: tmp} do
    start_supervised!(Fake)
    %{settings: settings} = setup = TestSetup.setup(tmp)

    server = %{
      "type" => "http",
      "url" => "http://127.0.0.1:8091/mcp",
      "headersHelper" => "~/no-clone/scripts/gitea-mcp-headers.sh"
    }

    File.write!(settings, Jason.encode!(%{"mcpServers" => %{"gitea" => server}}))
    refute File.exists?(Path.join(setup.homes, "no-clone"))
    {:ok, setup}
  end

  defwhen ~r/^Conductor starts the Engineer of a Card in Build\z/, _, %{card: card} do
    drag_into_build(card)
  end

  defthen ~r/^the Card user's home holds the Gitea MCP header script of Conductor's repo\z/,
          _,
          %{home: home, card_settings: card_settings} do
    copy = Path.join([home, ".hooks", "gitea-mcp-headers.sh"])
    assert File.read!(copy) == File.read!(@script)
    assert Bitwise.band(File.stat!(copy).mode, 0o100) != 0

    assert %{"mcpServers" => %{"gitea" => %{"headersHelper" => ^copy}}} =
             Jason.decode!(File.read!(card_settings))

    :ok
  end

  # Scenario: A session cannot type into the TechLead's tmux pane

  defgiven ~r/^an Engineer session runs\z/, _, _ do
    {:ok, %{scope: Scope.for_engineer("conductor#623")}}
  end

  defwhen ~r/^the Engineer runs tmux send-keys on the target tech-lead\z/, _, %{scope: scope} do
    {:ok,
     %{
       answer:
         Authorizer.authorize_command(scope, bash("tmux send-keys -t tech-lead hi Enter"), [])
     }}
  end

  defthen ~r/^the tool policy refuses the command and names the rule type_into_tech_lead\z/,
          _,
          %{answer: answer} do
    assert {:refused, :type_into_tech_lead, _use} = answer
    :ok
  end

  # Scenario: A push to master gets the pull request hint

  defwhen ~r/^the Engineer runs git push origin master\z/, _, %{scope: scope} do
    {:ok, %{answer: Authorizer.authorize_command(scope, bash("git push origin master"), [])}}
  end

  defthen ~r/^the tool policy refuses the command and tells the Engineer to open a pull request\z/,
          _,
          %{answer: answer} do
    assert {:refused, :push_master, use} = answer
    assert use =~ "open the pull request"
    refute use =~ ~r/dendral-platform/i
    :ok
  end

  # Scenario: No file of Conductor names Dendral-Platform's scripts folder

  defgiven ~r/^the merged master\z/, _, _ do
    :ok
  end

  defwhen ~r/^the test greps lib, config, priv and guides\z/, _, _ do
    {:ok, %{hits: DendralPlatformPaths.hits()}}
  end

  defthen ~r/^no line names projects\/dendral-platform\/scripts or zellij\z/, _, %{hits: hits} do
    assert hits == []
    :ok
  end

  defp bash(command),
    do: %{tool: "Bash", input: %{"command" => command}, card: nil, labels: [], label_ids: %{}}
end
