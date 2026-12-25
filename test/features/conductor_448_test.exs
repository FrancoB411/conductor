defmodule Conductor.Features.Conductor448Test do
  # dendral/conductor#448: the `card-title` rule of the Stop hook reads the whole reply. A Card named with its title
  # makes each later short "card <n>" of the same number pass, so the Owner never reads the same reply twice.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-448.feature"

  alias Conductor.Core.ReplyScan

  defgiven ~r/^a reply holds "card 447: The Owner grants the move" and later "To start card 447"\z/,
           _,
           _ do
    {:ok,
     %{
       reply:
         "card 447: The Owner grants the move is ready to build.\n\n" <>
           "To start card 447, move it into Build."
     }}
  end

  defgiven ~r/^a reply holds "card 447" and no full name of card 447\z/, _, _ do
    {:ok,
     %{
       reply:
         "card 446: The board shows each Stop is done. To start card 447, move it into Build."
     }}
  end

  defwhen ~r/^the Stop hook scans the reply\z/, _, %{reply: reply} do
    {:ok, %{found: ReplyScan.stop(reply, :tech_lead, ["/home/s"], [])}}
  end

  defthen ~r/^it finds no card-title problem\z/, _, %{found: found} do
    assert found == nil
  end

  defthen ~r/^it refuses the reply for card-title\z/, _, %{found: found} do
    assert found.reason =~ ~s(- card-title: )
    assert found.reason =~ ~s(Found: "card 447")
  end
end
