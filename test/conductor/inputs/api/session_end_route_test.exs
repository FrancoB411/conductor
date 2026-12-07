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
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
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
    tmp = Path.join(System.tmp_dir!(), "conductor-117-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(tmp) end)
    card = card_in("Build")
    homes = TestSetup.card_users(tmp)

    clone =
      Path.join([
        homes,
        "card-" <> String.replace(card, "#", "-"),
        String.replace(card, "#", "-")
      ])

    # The Card's Linux user reads the transcripts of its clone (`ClaudeCode.Place`) through sudo, and here sudo refuses,
    # as a real `sudo -n` does with no rule for that user. A refusal of a file mode would not hold: CI runs as root.
    refusing = Path.join(tmp, "refusing-sudo")
    File.mkdir_p!(refusing)

    File.write!(
      Path.join(refusing, "sudo"),
      "#!/bin/sh\necho 'sudo: a password is required' >&2\nexit 1\n"
    )

    File.chmod!(Path.join(refusing, "sudo"), 0o755)
    path = System.get_env("PATH")
    System.put_env("PATH", refusing <> ":" <> path)
    on_exit(fn -> System.put_env("PATH", path) end)
    File.mkdir_p!(Path.join(clone, ".git"))

    engineer = Application.fetch_env!(:conductor, :ai_session)
    Application.put_env(:conductor, :ai_session, ClaudeCode)
    on_exit(fn -> Application.put_env(:conductor, :ai_session, engineer) end)

    log =
      capture_log(fn ->
        reply = post_json(owner, %{"card" => card, "exit_code" => 1, "started_at" => 1})
        assert json_response(reply, 201)["recorded"]["tokens"] == nil
      end)

    assert log =~ "could not count the tokens of the session of #{card}"
    assert [%SessionEnd{exit_code: 1, tokens: nil}] = SessionEnds.of_card(card)
  end
end
