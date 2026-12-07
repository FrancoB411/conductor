defmodule Conductor.Inputs.API.EngineerStateServerTest do
  # conductor#121: a hook that reaches a real server of the Endpoint, as the hook script sends it, is recorded. A real
  # server no longer holds the body of a reply that it sent, so the record of a hook must not read it: the scan marks a
  # refused reply on the conn.
  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false
  import Conductor.Test.APIRequests, only: [card_in: 1, clock_fact: 0]

  alias Conductor.StateKeeperReads
  alias Conductor.Test.HookServer
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = clock_fact()
    card = card_in("Build")
    server = start_supervised!(HookServer)
    {:ok, card: card, url: HookServer.url(server), token: TokenFiles.engineer(card)}
  end

  defp stop(%{url: url, token: token, card: card}, reply) do
    Req.post!(url <> "/api/hooks/stop?answer=claude_code",
      json: %{
        "hook_event_name" => "Stop",
        "last_assistant_message" => reply,
        "stop_hook_active" => false
      },
      headers: [
        {"authorization", "Bearer " <> token},
        {"x-test-linux-user", LinuxUserHeader.card_user(card)}
      ],
      retry: false
    )
  end

  test "the end of a turn is recorded", %{card: card} = context do
    assert stop(context, "Done.").body == %{"checked" => true}
    assert %{hook: "Stop", text: "Done."} = StateKeeperReads.session(card)
  end

  test "a reply that the scan refuses ends no turn", %{card: card} = context do
    assert %{"decision" => "block"} =
             stop(context, "I cloned https://bot:s3cretpw@gitea:3000/x.git").body

    assert StateKeeperReads.session(card) == nil
  end
end
