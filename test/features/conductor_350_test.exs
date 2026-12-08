defmodule Conductor.Features.Conductor350Test do
  # dendral/conductor#350: Conductor tells an Engineer only of comments by others. The Engineer writes a comment with
  # the Gitea tool, and its PreToolUse hook goes through the real Endpoint's hook route, as the hook script sends it.
  # The route gives the tool the comment with the mark from=engineer, and the test GitHost
  # (test/support/adapters/git_host/fake.ex) keeps the comment as Gitea would. The test Engineer
  # (test/support/fake_ai_session.ex) records each notice.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-350.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Phoenix.ConnTest
  import Plug.Conn

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Test.APIRequests
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = APIRequests.clock_fact()
    BoardActions.start_board()
  end

  # A Card in Build whose Engineer runs between turns and has an open pull request.
  defgiven ~r/^the Engineer of a Card in Build\z/, _, %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    HookPass.send(card, "Stop", DateTime.utc_now(), %{})
    reconcile()
    assert FakeAISession.starts() == [card]
    :ok
  end

  defwhen ~r/^the Engineer writes a comment on its Card and leaves out the mark from=engineer\z/,
          _,
          %{card: card} do
    [repo, number] = String.split(card, "#")

    hook = %{
      "hook_event_name" => "PreToolUse",
      "tool_name" => "mcp__gitea__issue_write",
      "tool_input" => %{
        "method" => "add_comment",
        "owner" => "dendral",
        "repo" => repo,
        "issue_number" => String.to_integer(number),
        "body" => "To the TechLead, from the Engineer of this Card: the plan needs one more line."
      }
    }

    reply =
      build_conn()
      |> APIRequests.as(LinuxUserHeader.card_user(card), Tokens.engineer(card))
      |> put_req_header("content-type", "application/json")
      |> post("/api/hooks/pre_tool_use?answer=claude_code", Jason.encode!(hook))
      |> json_response(200)

    # Claude Code runs the tool with the updated input, so Gitea keeps that body.
    assert %{"hookSpecificOutput" => %{"permissionDecision" => "allow", "updatedInput" => input}} =
             reply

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
