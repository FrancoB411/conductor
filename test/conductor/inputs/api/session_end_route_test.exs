defmodule Conductor.Inputs.API.SessionEndRouteTest do
  # conductor#117: the replies of the route of the end of an Engineer session that the scenarios do not reach. A report
  # that the route cannot read names why, and a token count that fails still records the end, with no tokens.
  # Not async: the StateKeeper is a named process, and a test changes the app's AI Session Adapter.
  use ExUnit.Case, async: false
  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3, card_in: 1]

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Core.Facts.SessionEnd
  alias Conductor.Runtime.StateKeeper.SessionEnds
  alias Conductor.Test.LinuxUserHeader

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, owner: as(build_conn(), LinuxUserHeader.owner(), nil)}
  end

  defp post_json(conn, params) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post("/api/hooks/session_end", Jason.encode!(params))
  end

  test "a report with no Card, an exit code over 255 or no start names what the route needs", %{
    owner: owner
  } do
    for params <- [
          %{},
          %{"card" => "conductor#1", "exit_code" => 256, "started_at" => 1},
          %{"card" => "conductor#1", "exit_code" => 0}
        ] do
      assert json_response(post_json(owner, params), 422)["reason"] =~
               "needs card, exit_code (0 to 255) and started_at"
    end
  end

  test "a token count that fails still records the end, with no tokens, and logs why", %{
    owner: owner
  } do
    # A short folder, so the transcript folder of the clone keeps its plain name (Claude Code hashes a name of over 200
    # characters).
    tmp = Path.join(System.tmp_dir!(), "conductor-117-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(tmp) end)
    card = card_in("Build")
    clone = Path.join([tmp, "engineers", String.replace(card, "#", "-")])
    projects = Path.join(tmp, "projects")
    File.mkdir_p!(Path.join([projects, String.replace(clone, ~r/[^a-zA-Z0-9]/, "-"), "a.jsonl"]))

    # A clone in the Engineer folder and no Card home: the Engineer runs as the Linux user of Conductor
    # (`ClaudeCode.Place`), so the count reads the transcripts itself, with no sudo, and fails on the folder `a.jsonl`.
    File.mkdir_p!(Path.join(clone, ".git"))

    engineer = Application.fetch_env!(:conductor, :ai_session)
    config = Application.fetch_env!(:conductor, ClaudeCode)
    Application.put_env(:conductor, :ai_session, ClaudeCode)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.merge(config, folder: Path.join(tmp, "engineers"), claude_projects: projects)
    )

    on_exit(fn ->
      Application.put_env(:conductor, :ai_session, engineer)
      Application.put_env(:conductor, ClaudeCode, config)
    end)

    log =
      capture_log(fn ->
        reply = post_json(owner, %{"card" => card, "exit_code" => 1, "started_at" => 1})
        assert json_response(reply, 201)["recorded"]["tokens"] == nil
      end)

    assert log =~ "could not count the tokens of the session of #{card}"
    assert [%SessionEnd{exit_code: 1, tokens: nil}] = SessionEnds.of_card(card)
  end
end
