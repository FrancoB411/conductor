defmodule Conductor.Features.Conductor507Test do
  # dendral/conductor#507: the Owner's click on an option of the question tool in the TechLead's session grants as
  # the typed line of that label does. The answer goes through the real Endpoint's PostToolUse hook, as in the
  # session, in the form of `AskUserQuestion` of Claude Code 2.1.316
  # (`Conductor.Test.APIRequests.question_answer/5`). The GitHost is the Fake.
  #
  # Each Card number of a scenario maps to a new number, so no Card or grant of another test meets it.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-507.feature"

  import Phoenix.ConnTest

  import Conductor.Test.APIRequests,
    only: [as: 3, call_tool: 3, card_in: 1, move_grants: 0, question_answer: 3]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    tech_lead = Conductor.Test.APIRequests.tech_lead_chat()
    start_supervised!(Fake)
    {:ok, %{tech_lead: tech_lead}}
  end

  defgiven ~r/^the TechLead asks with the question tool, and one option is "(?<option>[^"]+)"\z/,
           %{option: option},
           %{tech_lead: tech_lead} do
    {option, card} = numbered(option)
    {:ok, %{session: tech_lead, options: [option, "Not now"], option: option, card: card}}
  end

  defgiven ~r/^the TechLead asks with the question tool, with the options "(?<one>[^"]+)" and "(?<two>[^"]+)"\z/,
           %{one: one, two: two},
           %{tech_lead: tech_lead} do
    {one, card} = numbered(one)
    {:ok, %{session: tech_lead, options: [one, two], card: card}}
  end

  defgiven ~r/^an Engineer asks with the question tool, and one option is "(?<option>[^"]+)"\z/,
           %{option: option},
           _state do
    {option, card} = numbered(option)
    own = card_in("Build")
    engineer = as(build_conn(), LinuxUserHeader.card_user(own), TokenFiles.engineer(own))
    {:ok, %{session: engineer, options: [option, "Not now"], option: option, card: card}}
  end

  defwhen ~r/^the Owner clicks (?:that option|it)\z/, _, %{
    session: session,
    options: options,
    option: option
  } do
    {:ok, %{reply: question_answer(session, options, option)}}
  end

  defwhen ~r/^the Owner clicks "(?<label>[^"]+)"\z/, %{label: label}, %{
    session: session,
    options: options
  } do
    {:ok, %{reply: question_answer(session, options, label)}}
  end

  defthen ~r/^Conductor records one grant of the move of conductor#\d+, and the TechLead's move_into_build succeeds\z/,
          _,
          %{reply: reply, card: card, tech_lead: tech_lead} do
    # The scan of the output still answers: the click returns nothing more to the model.
    assert %{"checked" => true} = json_response(reply, 200)

    assert [%{via: "tech lead click", line: line, granted_by: owner}] =
             Enum.filter(move_grants(), &(&1.card == card))

    assert line == "start #{card}"
    assert owner == LinuxUserHeader.owner()

    assert %{"isError" => false} = call_tool(tech_lead, "move_into_build", %{card: card})
    Oban.drain_queue(queue: :default)
    assert Fake.moves(card) == ["Build"]
  end

  defthen ~r/^Conductor records no grant\z/, _, %{reply: reply, card: card} do
    assert %{"checked" => true} = json_response(reply, 200)
    assert Enum.filter(move_grants(), &(&1.card == card)) == []
  end

  # `option` with its Card number mapped to a new number, which the Fake holds as a Card; and that Card.
  defp numbered(option) do
    card = "conductor##{900_000 + System.unique_integer([:positive])}"
    Fake.add_card(card)
    {String.replace(option, ~r/conductor#\d+/, card), card}
  end
end
