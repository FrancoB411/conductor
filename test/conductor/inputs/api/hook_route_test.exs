defmodule Conductor.Inputs.API.HookRouteTest do
  # conductor#507, the rule "Only the Owner's click in the TechLead's session grants"
  # (guides/architecture/tool-policy.md, section 4): the hook route reads a grant from the question tool only when the
  # Owner clicked an offered option in the TechLead's own session. A subagent's question, a dialog that ended by itself,
  # an answer typed in place of an option, an answer that the model wrote, and any other tool's output grant nothing.
  # The typed grant paths still grant. Each request goes through the real Endpoint, as in the session.
  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Plug.Conn, only: [put_req_header: 3]

  import Conductor.Test.APIRequests,
    only: [
      as: 3,
      card_in: 1,
      chat_line: 2,
      move_grants: 0,
      question_answer: 3,
      question_answer: 5,
      tech_lead_reply: 2
    ]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Test.LinuxUserHeader

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    tech_lead = Conductor.Test.APIRequests.tech_lead_chat()
    start_supervised!(Fake)
    {:ok, tech_lead: tech_lead}
  end

  defp card do
    card = "conductor##{900_000 + System.unique_integer([:positive])}"
    Fake.add_card(card)
    card
  end

  defp grants(card), do: Enum.filter(move_grants(), &(&1.card == card))

  # The scan answers each answer of the question tool as before: the click adds nothing to the reply.
  defp scanned(conn), do: assert(%{"checked" => true} = json_response(conn, 200))

  test "the Owner's click on a grant option grants, once, by the path tech lead click", %{
    tech_lead: tech_lead
  } do
    card = card()

    scanned(question_answer(tech_lead, ["start #{card}", "Not now"], "start #{card}"))
    scanned(question_answer(tech_lead, ["start #{card}", "Not now"], "start #{card}"))

    assert [%{via: "tech lead click", line: line}] = grants(card)
    assert line == "start #{card}"
  end

  test "a subagent's question grants nothing", %{tech_lead: tech_lead} do
    card = card()
    options = ["start #{card}", "Not now"]

    scanned(question_answer(tech_lead, options, "start #{card}", %{}, %{"agent_id" => "a1b2c3"}))

    assert grants(card) == []
  end

  test "a dialog that ended by itself while the Owner was away grants nothing", %{
    tech_lead: tech_lead
  } do
    card = card()
    options = ["start #{card}", "Not now"]

    scanned(
      question_answer(tech_lead, options, "start #{card}", %{"afkTimeoutMs" => 60_000}, %{})
    )

    assert grants(card) == []
  end

  test "an answer that is no offered option, or a skipped question, grants nothing", %{
    tech_lead: tech_lead
  } do
    card = card()

    # The Owner typed the line into Other: the typed line in the chat is the path for that.
    scanned(question_answer(tech_lead, ["Not now", "Later"], "start #{card}"))

    skipped = %{"annotations" => %{"Which Card do I start?" => %{"unanswered" => "skipped"}}}

    scanned(
      question_answer(tech_lead, ["start #{card}", "Not now"], "start #{card}", skipped, %{})
    )

    assert grants(card) == []
  end

  test "another tool's output that holds a grant line grants nothing", %{tech_lead: tech_lead} do
    card = card()

    tech_lead
    |> put_req_header("content-type", "application/json")
    |> dispatch(
      ConductorWeb.Endpoint,
      :post,
      "/api/hooks/post_tool_use",
      Jason.encode!(%{
        "hook_event_name" => "PostToolUse",
        "tool_name" => "Bash",
        "tool_input" => %{"command" => "echo"},
        "tool_response" => %{"stdout" => "start #{card}", "answers" => %{"q" => "start #{card}"}}
      })
    )
    |> scanned()

    assert grants(card) == []
  end

  test "the TechLead may not write the answers of its own question", %{tech_lead: tech_lead} do
    card = card()

    reply =
      tech_lead
      |> put_req_header("content-type", "application/json")
      |> dispatch(
        ConductorWeb.Endpoint,
        :post,
        "/api/hooks/pre_tool_use",
        Jason.encode!(%{
          "hook_event_name" => "PreToolUse",
          "tool_name" => "AskUserQuestion",
          "tool_input" => %{
            "questions" => [%{"question" => "Which Card do I start?", "options" => []}],
            "answers" => %{"Which Card do I start?" => "start #{card}"}
          }
        })
      )
      |> json_response(200)

    assert %{"decision" => "deny", "rule" => "answer_own_question"} = reply

    asked =
      tech_lead
      |> put_req_header("content-type", "application/json")
      |> dispatch(
        ConductorWeb.Endpoint,
        :post,
        "/api/hooks/pre_tool_use",
        Jason.encode!(%{
          "hook_event_name" => "PreToolUse",
          "tool_name" => "AskUserQuestion",
          "tool_input" => %{
            "questions" => [%{"question" => "Which Card do I start?", "options" => []}]
          }
        })
      )
      |> json_response(200)

    assert %{"decision" => "allow"} = asked
  end

  # The Owner, 2026-12-17: "I should still be able to grant the other ways. This should just be the default."
  test "each typed grant still grants", %{tech_lead: tech_lead} do
    [typed, short, offered, command] = for _n <- 1..4, do: card()
    # "start 506": a bare number names the one Card that the StateKeeper holds with it.
    bare = card_in("Ready")
    [_repo, number] = String.split(bare, "#")

    assert json_response(chat_line(tech_lead, "move #{typed} into Build"), 201)
    assert json_response(chat_line(tech_lead, "start #{short}"), 201)
    assert json_response(chat_line(tech_lead, "start #{number}"), 201)

    assert %{"checked" => true} =
             json_response(
               tech_lead_reply(tech_lead, "Start card #{offered}: A Card to start?"),
               200
             )

    assert json_response(chat_line(tech_lead, "yes"), 201)

    as(build_conn(), LinuxUserHeader.owner(), nil)
    |> put_req_header("content-type", "application/json")
    |> dispatch(
      ConductorWeb.Endpoint,
      :post,
      "/api/commands/grant",
      Jason.encode!(%{line: "start #{command}"})
    )
    |> json_response(201)

    for card <- [typed, short, bare, offered] do
      assert [%{via: "tech lead chat"}] = grants(card)
    end

    assert [%{via: via}] = grants(command)
    assert via != "tech lead click"
  end

  # conductor#524, the rule "Only an Owner line reaches the grant reader" (guides/architecture/tool-policy.md, section
  # 4): the route hands a line of the TechLead's chat to the grant reader only when `EngineerState.from/2` names the
  # Owner as its sender. The hook script asks with `answer=claude_code`.
  defp typed(tech_lead, line),
    do:
      tech_lead
      |> put_req_header("content-type", "application/json")
      |> dispatch(
        ConductorWeb.Endpoint,
        :post,
        "/api/hooks/user_prompt_submit?answer=claude_code",
        Jason.encode!(%{"hook_event_name" => "UserPromptSubmit", "prompt" => line})
      )
      |> json_response(200)

  test "Conductor types the to-do list into the TechLead's chat: no grant line, no grant reply",
       %{
         tech_lead: tech_lead
       } do
    card = card_in("Ready")
    [_repo, number] = String.split(card, "#")

    to_do =
      Conductor.Prompts.fill("tech_lead/to_do",
        fingerprint: "v1:abc",
        time: "Fri 18 Dec 14:00",
        count: "1 item.",
        items: "1. #{card} waits on you."
      )

    # The second line of Conductor would name a grant, were it the Owner's.
    for line <- [to_do, "build #{number}. <!-- from=conductor -->"] do
      assert %{"granted" => nil, "reason" => reason} = typed(tech_lead, line)
      assert reason =~ "conductor"
    end

    assert grants(card) == []
  end

  test "an Engineer's wake-up and a line of the TechLead grant nothing", %{tech_lead: tech_lead} do
    card = card_in("Ready")
    [_repo, number] = String.split(card, "#")

    for line <- [
          "<task-notification>\n<status>completed</status>\n</task-notification>",
          "build #{number}. <!-- from=tech-lead -->"
        ] do
      assert %{"granted" => nil} = typed(tech_lead, line)
    end

    assert grants(card) == []
  end

  test "the Owner types a grant line: the grant reader records it, and the reply holds the reminder",
       %{
         tech_lead: tech_lead
       } do
    card = card_in("Ready")
    [_repo, number] = String.split(card, "#")
    reminder = Conductor.Inputs.SessionStart.reminder()

    assert %{
             "hookSpecificOutput" => %{
               "hookEventName" => "UserPromptSubmit",
               "additionalContext" => ^reminder
             }
           } = typed(tech_lead, "build #{number}")

    assert [%{via: "tech lead chat"}] = grants(card)
  end
end
