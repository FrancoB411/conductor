defmodule Conductor.Features.Conductor350Test do
  # dendral/conductor#350: Conductor tells an Engineer only of comments by others. The Engineer writes a comment with
  # the Gitea tool. The step runs the real PreToolUse hook: the ClaudeCode Adapter writes the settings of the session,
  # and the step runs the hook command of those settings, as Claude Code runs it, with the hook input on stdin. The hook
  # calls a real server of the Endpoint on a free port (test/support/hook_server.ex), and prints the input that Claude
  # Code gives the tool. The test GitHost (test/support/adapters/git_host/fake.ex) keeps the comment as Gitea would, and
  # the test Engineer (test/support/fake_ai_session.ex) records each notice.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps change the app's config, and the StateKeeper, the test GitHost and the test Engineer are
  # named processes.
  use Cabbage.Feature, async: false, file: "conductor-350.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Test.APIRequests
  alias Conductor.Test.HookServer

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = APIRequests.clock_fact()
    tmp = Path.join(System.tmp_dir!(), "conductor-350-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    config = Application.fetch_env!(:conductor, ClaudeCode)

    on_exit(fn ->
      Application.put_env(:conductor, ClaudeCode, config)
      File.rm_rf!(tmp)
    end)

    server = start_supervised!(HookServer)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.merge(config,
        folder: Path.join(tmp, "engineers"),
        api_urls: [HookServer.url(server)]
      )
    )

    homes = TestSetup.card_users(tmp)
    {:ok, board} = BoardActions.start_board()
    {:ok, Map.put(board, :homes, homes)}
  end

  # A Card in Build whose Engineer runs between turns and has an open pull request, with the settings and the hook of
  # its session.
  defgiven ~r/^the Engineer of a Card in Build\z/, _, %{card: card, homes: homes} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    HookPass.send(card, "Stop", DateTime.utc_now(), %{})
    reconcile()
    assert FakeAISession.starts() == [card]

    home = TestSetup.card_home(homes, card)
    :ok = ClaudeCode.write_settings(card, [], [])
    dir = Path.join(home, String.replace(card, "#", "-"))
    File.mkdir_p!(dir)
    settings = dir |> Path.join(".claude/settings.local.json") |> File.read!() |> Jason.decode!()
    {:ok, %{session: %{dir: dir, settings: settings}}}
  end

  defwhen ~r/^the Engineer writes a comment on its Card and leaves out the mark from=engineer\z/,
          _,
          %{card: card, session: session} do
    [repo, number] = String.split(card, "#")

    call = %{
      "tool_name" => "mcp__gitea__issue_write",
      "tool_input" => %{
        "method" => "add_comment",
        "owner" => "dendral",
        "repo" => repo,
        "issue_number" => String.to_integer(number),
        "body" => "To the TechLead, from the Engineer of this Card: the plan needs one more line."
      }
    }

    {out, 0} = HookServer.run_hook(session, call)

    # Claude Code runs the tool with the updated input that the hook prints, so Gitea keeps that body.
    assert %{
             "hookSpecificOutput" => %{
               "hookEventName" => "PreToolUse",
               "permissionDecision" => "allow",
               "updatedInput" => input
             }
           } = Jason.decode!(out)

    assert Map.delete(input, "body") == Map.delete(call["tool_input"], "body")
    Fake.post_comment(card, input["body"], :card)
    reconcile()
    Oban.drain_queue(queue: :default, with_scheduled: true)
    {:ok, %{body: input["body"]}}
  end

  defthen ~r/^the comment on the Card ends with the mark from=engineer\z/, _, %{body: body} do
    assert String.ends_with?(body, "<!-- from=engineer -->")
    assert body =~ "the plan needs one more line."
    assert length(String.split(body, "from=engineer")) == 2
    :ok
  end

  defthen ~r/^Conductor does not tell the Engineer of a new comment\z/, _, _ do
    assert FakeAISession.notices() == []
    :ok
  end
end
