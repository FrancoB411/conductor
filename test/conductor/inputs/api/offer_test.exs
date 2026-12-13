defmodule Conductor.Inputs.API.OfferTest do
  # conductor#461: "yes" reads the offer from the last line of the TechLead's last reply, and only while the TechLead
  # waits between turns. Each line typed into the chat starts a turn, so it ends the offer: an old offer never turns a
  # later "yes" into a grant. Each request goes through the real Endpoint, as in the TechLead's chat.
  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Plug.Conn, only: [put_req_header: 3]
  import Conductor.Test.APIRequests, only: [as: 3, chat_line: 2, tech_lead_reply: 2]

  alias Conductor.Test.LinuxUserHeader

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, tech_lead: Conductor.Test.APIRequests.tech_lead_chat()}
  end

  defp card, do: "conductor##{System.unique_integer([:positive])}"
  defp offer(card), do: "Start card #{card}: A Card to start?"

  defp reply(tech_lead, text),
    do: assert(%{"checked" => true} = json_response(tech_lead_reply(tech_lead, text), 200))

  # The reply to the Owner's line: 201 with the grants, or 200 with why it grants nothing.
  defp say(tech_lead, line) do
    conn = chat_line(tech_lead, line)
    assert conn.status in [200, 201]
    Jason.decode!(conn.resp_body)
  end

  defp granted(%{"granted" => granted}),
    do: for(%{"card" => card} <- List.wrap(granted), do: card)

  test "the Owner's next line starts a turn and ends the offer, so a later yes grants nothing", %{
    tech_lead: tech_lead
  } do
    reply(tech_lead, offer(card()))

    assert %{"granted" => nil} = say(tech_lead, "let me think")
    assert %{"granted" => nil, "reason" => why} = say(tech_lead, "yes")
    assert why =~ "no move is offered"
  end

  test "a yes grants the one offered Card; a second yes grants nothing", %{tech_lead: tech_lead} do
    offered = card()
    reply(tech_lead, "I read the Card.\n\n" <> offer(offered) <> "\n\n")

    assert granted(say(tech_lead, "go")) == [offered]
    assert %{"granted" => nil} = say(tech_lead, "do it")
  end

  # The Stop hook refuses an offer with no title (the rule card-title), so no such reply stands as the last one.
  test "only the last non-blank line offers: an offer above it, or one with markup, grants nothing",
       %{
         tech_lead: tech_lead
       } do
    for text <- [
          offer(card()) <> "\n\nShall I file a follow-up Card?",
          "**" <> offer(card()) <> "**",
          "Start card #{card()}: A Card to start"
        ] do
      reply(tech_lead, text)
      assert %{"granted" => nil} = say(tech_lead, "yes"), text
    end
  end

  test "a line that Conductor typed starts a turn too, so it ends the offer", %{
    tech_lead: tech_lead
  } do
    reply(tech_lead, offer(card()))

    assert %{"granted" => nil} =
             say(tech_lead, "Card conductor#1: A Card waits on you. <!-- from=conductor -->")

    assert %{"granted" => nil} = say(tech_lead, "yes")
  end

  test "the Owner's yes with the Command grant reads the same reply", %{tech_lead: tech_lead} do
    offered = card()
    reply(tech_lead, offer(offered))

    owner = as(build_conn(), LinuxUserHeader.owner(), nil)

    response =
      owner
      |> put_req_header("content-type", "application/json")
      |> dispatch(
        ConductorWeb.Endpoint,
        :post,
        "/api/commands/grant",
        Jason.encode!(%{line: "yes"})
      )
      |> json_response(201)

    assert granted(response) == [offered]
  end
end
