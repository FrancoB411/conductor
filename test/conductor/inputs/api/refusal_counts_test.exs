defmodule Conductor.Inputs.API.RefusalCountsTest do
  @moduledoc """
  Keeps the rule "Each refusal and each warning of Conductor has a count" (conductor#761;
  guides/architecture/tool-policy.md, section 3). It lists each rule of the tool policy, from the Authorizer, and each
  rule of the reply scan, from the source of `Conductor.Core.ReplyScan` and `Conductor.Core.Helpers.Redact`. It
  breaks each rule once through the real Endpoint, and reads the count. So a new rule fails here until it has a case.
  """

  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false
  use Mimic

  import Conductor.Test.APIRequests,
    only: [as: 3, call_tool: 3, clock_fact: 0, hook: 3, sessions: 0]

  import Phoenix.ConnTest

  alias Conductor.Authorizer
  alias Conductor.FakeAISession
  alias Conductor.Runtime.Storage.RefusalCounts
  alias Conductor.Test.LinuxUserHeader

  @endpoint ConductorWeb.Endpoint

  # One tool call that each deny rule refuses.
  @calls %{
    push_master: {"Bash", %{"command" => "git push origin master"}},
    remove_irreversible:
      {"Bash", %{"command" => "tea issues edit 5 --remove-labels change/irreversible"}},
    forge_owner_line: {"Bash", %{"command" => "curl http://localhost:4010/api/hooks/stop"}},
    type_into_tech_lead: {"Bash", %{"command" => "tmux send-keys -t tech-lead yes"}},
    edit_policy_files: {"Edit", %{"file_path" => ".claude/settings.local.json"}},
    secret_file: {"Read", %{"file_path" => ".envrc"}},
    file_outside_git: {"Edit", %{"file_path" => "outside.txt"}},
    locked_file: {"Edit", %{"file_path" => "AGENTS.md"}},
    production_command: {"Bash", %{"command" => "tofu apply"}},
    long_command_in_foreground: {"Bash", %{"command" => "mix test"}},
    answer_own_question: {"AskUserQuestion", %{"questions" => [], "answers" => %{"a" => "b"}}},
    ask_with_comment: {"AskUserQuestion", %{"questions" => []}}
  }

  # One reply of the TechLead that breaks each reply rule, and no other.
  @replies %{
    "time-zone" => "The backup runs at 07:00 UTC.",
    "cleanup" => "Please archive the dead sessions in the sidebar.",
    "allowlist" => "Then push:\n```\ngit push origin fix/295-x\n```",
    "card-title" => "Card 298 is ready.",
    "sentence-length" => String.duplicate("word ", 26),
    "data-acts" => "The Card waits in Review.",
    "checked" => "I propose a new list."
  }

  # One text that holds each secret form, and no other: the samples of test/conductor/core/reply_scan_test.exs.
  @texts %{
    "a Bearer or Basic credential" => "curl -H 'X: Bearer eyJhbGciOi.J9x-1'",
    "the value of an Authorization header" => "Authorization: token9f8e7d6c",
    "the value of a secret name" => "GITEA_TOKEN=fa4e70k3n9d2",
    "the password of a URL" => "git clone https://bot:pa55w0rd@gitea:3000/x.git",
    "a session path" => "see /home/dendral-session/conductor/README.md"
  }

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    stub(FakeAISession, :allowed_commands, fn _session -> ["git push"] end)

    stub(FakeAISession, :file_facts, fn _card, path ->
      %{inside: path != "outside.txt", ignored: false, relative: path}
    end)

    # The first Clock Fact saves the counts that an earlier test left.
    :ok = clock_fact()
    {:ok, sessions()}
  end

  defp stop(conn, reply, active \\ false),
    do: hook(conn, "stop", %{"last_assistant_message" => reply, "stop_hook_active" => active})

  # What each count grows by while `requests` run, by hook, rule and Role. It sums the days, so a test that runs over
  # midnight UTC gives the same answer.
  defp grown(requests) do
    before = by_rule()
    requests.()
    :ok = clock_fact()

    for {key, count} <- by_rule(), more = count - Map.get(before, key, 0), more > 0, into: %{} do
      {key, more}
    end
  end

  defp by_rule do
    Enum.reduce(RefusalCounts.saved(), %{}, fn {{_day, hook, rule, role}, count}, sums ->
      Map.update(sums, {hook, rule, role}, count, &(&1 + count))
    end)
  end

  # Each name that `name` finds in the source of `file`: `name` gives the name of one node, or nil.
  defp names(file, name) do
    {_source, names} =
      file
      |> File.read!()
      |> Code.string_to_quoted!()
      |> Macro.prewalk([], fn node, names -> {node, List.wrap(name.(node)) ++ names} end)

    names |> Enum.uniq() |> Enum.sort()
  end

  # The reply rules: `Conductor.Core.ReplyScan` writes the name of each one first in a pair, as in
  # `{"time-zone", time(prose)}`.
  defp reply_rules do
    names("lib/conductor/core/reply_scan.ex", fn
      {name, _found} when is_binary(name) -> name
      _node -> nil
    end)
  end

  # The secret forms: `Redact` writes the name of each one first in a triple, before its pattern, and the session path
  # alone in a list.
  defp secret_forms do
    names("lib/conductor/core/helpers/redact.ex", fn
      {:{}, _meta, [name, {:sigil_r, _, _} | _]} -> name
      ["a " <> _ = name] -> name
      _node -> nil
    end)
  end

  test "each deny rule of the tool policy counts one refusal for each Role that it refuses",
       conns do
    for role <- [:tech_lead, :engineer], %{id: rule} <- Authorizer.deny_rules(role) do
      assert {tool, input} = @calls[rule], "the rule #{rule} has no case in @calls"
      call = %{"tool_name" => tool, "tool_input" => input}

      assert grown(fn ->
               assert hook(conns[role], "pre_tool_use", call)["rule"] == Atom.to_string(rule)
             end) == %{{"pre_tool_use", Atom.to_string(rule), Atom.to_string(role)} => 1}
    end
  end

  test "each reply rule counts one refusal of the TechLead", %{tech_lead: tech_lead} do
    assert Enum.sort(Map.keys(@replies)) == reply_rules()

    for {rule, reply} <- @replies do
      assert grown(fn -> assert stop(tech_lead, reply)["decision"] == "block" end) ==
               %{{"stop", rule, "tech_lead"} => 1}
    end
  end

  test "each secret form counts one refusal of a reply, and one warning of a tool output",
       conns do
    assert Enum.sort(Map.keys(@texts)) == secret_forms()

    for {form, text} <- @texts, role <- [:tech_lead, :engineer] do
      assert grown(fn ->
               assert stop(conns[role], text)["decision"] == "block"
               output = %{"tool_response" => text}
               assert hook(conns[role], "post_tool_use", output)["decision"] == "block"
             end) == %{
               {"stop", form, Atom.to_string(role)} => 1,
               {"post_tool_use", form, Atom.to_string(role)} => 1
             }
    end
  end

  test "a reply that breaks one rule twice counts it once", %{tech_lead: tech_lead} do
    reply = ~s(I propose a list.\nChecked: https://x.org/a "z"; https://x.org/b "z")
    assert grown(fn -> stop(tech_lead, reply) end) == %{{"stop", "checked", "tech_lead"} => 1}
  end

  test "an allowed call, a clean reply, a clean output and a reply after a refusal count nothing",
       %{tech_lead: tech_lead, engineer: engineer} do
    assert grown(fn ->
             hook(engineer, "pre_tool_use", %{"tool_name" => "Bash", "tool_input" => %{}})
             stop(tech_lead, "All done.")
             stop(tech_lead, "Card 298 is ready.", true)
             hook(engineer, "post_tool_use", %{"tool_response" => "3 files changed"})
           end) == %{}
  end

  describe "the query refusals" do
    test "the Owner and the TechLead read it, and an Engineer may not", conns do
      owner = as(build_conn(), LinuxUserHeader.owner(), nil)

      for conn <- [owner, conns.tech_lead], days <- ["1", "56"] do
        reply = get(conn, "/api/queries/refusals", %{days: days})
        assert %{"refusals" => lines} = json_response(reply, 200)
        assert is_list(lines)
      end

      reply = get(conns.engineer, "/api/queries/refusals", %{days: "7"})
      assert json_response(reply, 403)["reason"] == "the Role engineer may not read_refusals"
    end

    test "an AI session may send the days as a number", %{tech_lead: tech_lead} do
      assert %{"isError" => false} = call_tool(tech_lead, "refusals", %{days: 7})
      assert %{"isError" => true} = call_tool(tech_lead, "refusals", %{days: 57})
    end

    test "days that are no whole number from 1 to 56 get 422", %{tech_lead: tech_lead} do
      for params <- [%{}, %{days: "0"}, %{days: "57"}, %{days: "7d"}, %{days: ["7"]}] do
        reply = get(tech_lead, "/api/queries/refusals", params)
        assert json_response(reply, 422)["reason"] =~ "days, a whole number from 1 to 56"
      end
    end
  end
end
