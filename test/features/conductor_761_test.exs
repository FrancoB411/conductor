defmodule Conductor.Features.Conductor761Test do
  # dendral/conductor#761: Conductor counts each refusal of its tool policy and of its reply rules, and each warning of
  # the scan of a tool output, by day, hook, rule and Role. The TechLead reads the counts with the query `refusals`.
  # Each step sends the hook as the hook script does, through the real Endpoint. The StateKeeper saves the counts at
  # the next Clock Fact, so each step that reads them sends one first.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-761.feature"

  import Conductor.Test.APIRequests, only: [call_tool: 3, clock_fact: 1, hook: 3, sessions: 0]

  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.RefusalCounts

  # Mon 2026-12-21, 4:00 AM EST.
  @t0 ~U[2026-12-21 09:00:00Z]
  @today ~D[2026-12-21]

  @push %{"tool_name" => "Bash", "tool_input" => %{"command" => "git push origin master"}}

  # A sentence of more than 25 words that names a Card by its number alone.
  @reply "The Engineer of card 447 reads each line of the scan and counts the words of each sentence so that the " <>
           "Owner reads a short reply fast and sees each wrong design early."

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)

    # The first Clock Fact saves the counts that an earlier test left, 8 days before the scenarios.
    clock_fact(DateTime.add(@t0, -8, :day))
    {:ok, sessions()}
  end

  # Scenario: The tool policy refuses a command

  defgiven ~r/^an Engineer calls a tool that the rule "push_master" refuses\z/, _, _ do
    {:ok, %{call: @push}}
  end

  defwhen ~r/^Conductor answers the hook\z/, _, %{engineer: engineer, call: call} do
    assert %{"decision" => "deny", "rule" => "push_master"} = hook(engineer, "pre_tool_use", call)
    clock_fact(@t0)
  end

  defthen ~r/^the count of "push_master" for Engineers grows by one for today\z/, _, _ do
    assert today() == %{{@today, "pre_tool_use", "push_master", "engineer"} => 1}
    :ok
  end

  # Scenario: The Stop hook refuses a reply

  defgiven ~r/^a reply of the TechLead breaks the rules "sentence-length" and "card-title"\z/,
           _,
           _ do
    {:ok, %{reply: @reply}}
  end

  defwhen ~r/^Conductor refuses the reply\z/, _, %{tech_lead: tech_lead, reply: reply} do
    assert %{"decision" => "block"} = stop(tech_lead, reply)
    clock_fact(@t0)
  end

  defthen ~r/^the count of each of the two rules grows by one\z/, _, _ do
    assert today() == %{
             {@today, "stop", "sentence-length", "tech_lead"} => 1,
             {@today, "stop", "card-title", "tech_lead"} => 1
           }

    :ok
  end

  # Scenario: The scan of a tool output finds something

  defgiven ~r/^a tool output holds a session path\z/, _, _ do
    {:ok, %{output: "see /home/dendral-session/conductor/README.md"}}
  end

  defwhen ~r/^Conductor warns the session\z/, _, %{engineer: engineer, output: output} do
    assert %{"decision" => "block"} =
             hook(engineer, "post_tool_use", %{"tool_response" => output})

    clock_fact(@t0)
  end

  defthen ~r/^the count of the scan grows by one for that finding\z/, _, _ do
    assert today() == %{{@today, "post_tool_use", "a session path", "engineer"} => 1}
    :ok
  end

  # Scenario: The TechLead reads the counts

  # Today and the 6 days before it are the last 7 days, so the refusal of 7 days ago does not count.
  defgiven ~r/^refusals on three days\z/, _, %{engineer: engineer, tech_lead: tech_lead} do
    for days_ago <- [7, 6, 3, 0] do
      hook(engineer, "pre_tool_use", @push)
      clock_fact(DateTime.add(@t0, -days_ago, :day))
    end

    stop(tech_lead, @reply)
    clock_fact(@t0)
  end

  defwhen ~r/^the TechLead asks for the refusals of the last 7 days\z/, _, %{tech_lead: tech_lead} do
    result = call_tool(tech_lead, "refusals", %{days: "7"})
    assert %{"isError" => false, "content" => [%{"text" => text}]} = result
    {:ok, %{text: text}}
  end

  defthen ~r/^it gets one line for each rule: the rule, the role and the count\z/, _, %{
    text: text
  } do
    assert Jason.decode!(text) == %{
             "from" => "2026-12-15",
             "to" => "2026-12-21",
             "refusals" => [
               line("pre_tool_use", "push_master", "engineer", 3),
               line("stop", "card-title", "tech_lead", 1),
               line("stop", "sentence-length", "tech_lead", 1)
             ]
           }

    :ok
  end

  defthen ~r/^no line holds a command, a reply or a secret\z/, _, %{text: text} do
    refute text =~ "git push"
    refute text =~ "The Engineer of card"
    :ok
  end

  # Scenario: The count cannot be saved

  defgiven ~r/^the database refuses a write\z/, _, _ do
    RefusalCounts.refuse_writes()
  end

  defwhen ~r/^the tool policy refuses a command\z/, _, %{engineer: engineer} do
    {:ok, %{answer: hook(engineer, "pre_tool_use", @push)}}
  end

  # The StateKeeper writes no count before the answer: the write waits for the next Clock Fact. So the answer needs no
  # write, and a write that fails or takes long never holds it.
  defthen ~r/^the session still gets the refusal in time\z/, _, %{answer: answer} do
    assert %{"decision" => "deny", "rule" => "push_master", "use" => "use a pull request" <> _} =
             answer

    assert %{stops: %{refusals: pending}} = :sys.get_state(StateKeeper)
    assert pending == %{{"pre_tool_use", "push_master", "engineer"} => 1}

    # The refused write loses no count: the next Clock Fact after it saves the count.
    clock_fact(@t0)
    assert today() == %{}
    RefusalCounts.allow_writes()
    clock_fact(DateTime.add(@t0, 1))
    assert today() == %{{@today, "pre_tool_use", "push_master", "engineer"} => 1}
    :ok
  end

  defp line(hook, rule, role, count),
    do: %{"hook" => hook, "rule" => rule, "role" => role, "count" => count}

  # The counts of today: none of an earlier test, whose counts have the day of the first Clock Fact.
  defp today,
    do: for({{@today, _, _, _}, _} = count <- RefusalCounts.saved(), into: %{}, do: count)

  defp stop(conn, reply),
    do: hook(conn, "stop", %{"last_assistant_message" => reply, "stop_hook_active" => false})
end
