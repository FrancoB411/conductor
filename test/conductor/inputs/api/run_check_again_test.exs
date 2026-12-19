defmodule Conductor.Inputs.API.RunCheckAgainTest do
  # conductor#204: the replies of the Command run_check_again that the scenarios do not reach, and the text that each
  # TechLead session gets at its start. The hook test runs the real hook script of the TechLead's settings, as Claude
  # Code runs it, against a real server of the Endpoint on a free port (test/support/hook_server.ex).
  # Not async: the StateKeeper is a named process, and a test changes the config of the ClaudeCode Adapter.
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3]

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.CardState
  alias Conductor.StateKeeperReads
  alias Conductor.Test.HookServer
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()

    {:ok,
     owner: as(build_conn(), LinuxUserHeader.owner(), nil),
     tech_lead: as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())}
  end

  defp post_json(conn, path, params) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post(path, Jason.encode!(params))
  end

  # A new Card with no text in `column`. The Board Sensor sends the Card's text before its column, so the Owner's move
  # approves the Card, and its walk stops at SpecValid (conductor#560).
  defp card_in(column) do
    card = "conductor##{System.unique_integer([:positive])}"
    :ok = StateKeeper.update(%Card{card: card})
    :ok = StateKeeper.update(%Column{card: card, column: column})
    card
  end

  defp run_again(conn, params), do: post_json(conn, "/api/commands/run_check_again", params)

  describe "the Command run_check_again" do
    test "the Owner runs a Check again too, and the Card keeps the request in memory only", %{
      owner: owner
    } do
      # The walk of a Card in Review with no text stops at SpecValid, so it runs MovedIntoBuild again, which passes.
      card = card_in("Review")

      assert json_response(run_again(owner, %{card: card, check: "MovedIntoBuild"}), 202) == %{
               "ran_again" => "MovedIntoBuild",
               "card" => card
             }

      facts = StateKeeperReads.facts(card)
      assert %{Conductor.Core.Lifecycle.Checks.MovedIntoBuild => at} = facts.run_again
      assert is_binary(at)

      # The saved row of the Card holds no request: a RollBack's older code reads each key of the row.
      refute Map.has_key?(CardState.new(card, facts).facts, "run_again")
    end

    # conductor#514: a request for Shipped reads the Card again first; a Card that the Board does not hold keeps the
    # Facts the StateKeeper has, and the Check runs on them.
    test "a request for Shipped of a merged Card that the Board does not hold runs it on the Facts it has",
         %{
           owner: owner
         } do
      start_supervised!(Fake)
      card = card_in("Done")
      :ok = StateKeeper.update(%PullRequest{card: card, number: 1, head: "c0ffee1", merged: true})

      assert json_response(run_again(owner, %{card: card, check: "Shipped"}), 202) == %{
               "ran_again" => "Shipped",
               "card" => card
             }

      assert StateKeeper.shipped(card) == :pass
    end

    # conductor#473: a request that runs nothing names why, and a Check that the walk does not reach keeps no request.
    test "a request for a Check after the stop of the walk gets 409 with the reason, and keeps nothing",
         %{
           tech_lead: tech_lead
         } do
      card = card_in("Review")

      assert %{"not_run" => "CIGreen", "card" => ^card, "reason" => reason} =
               json_response(run_again(tech_lead, %{card: card, check: "CIGreen"}), 409)

      assert reason ==
               "the walk stops at SpecValid first, so CIGreen does not run, and Conductor keeps no request"

      refute Map.has_key?(StateKeeperReads.facts(card), :run_again)
    end

    test "a request for the Check that stops the walk, with no fix, gets 409 with the reason, and keeps it",
         %{
           tech_lead: tech_lead
         } do
      card = card_in("Review")

      assert %{"not_run" => "SpecValid", "reason" => reason} =
               json_response(run_again(tech_lead, %{card: card, check: "SpecValid"}), 409)

      assert reason ==
               "SpecValid gives Fail again, and it has no fix Command: it waits on its Facts"

      assert %{Conductor.Core.Lifecycle.Checks.SpecValid => _at} =
               StateKeeperReads.facts(card).run_again
    end

    test "a name of no Check gets 422 with the name of each Check, and makes no atom", %{
      tech_lead: tech_lead
    } do
      card = card_in("Review")
      name = "NoSuchCheck#{System.unique_integer([:positive])}"

      assert %{"error" => "unprocessable", "reason" => reason} =
               json_response(run_again(tech_lead, %{card: card, check: name}), 422)

      assert reason =~ "no Check named #{name}; the Checks are "
      assert reason =~ "CodeReviewPassed"
      assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
      refute Map.has_key?(StateKeeperReads.facts(card), :run_again)
    end

    test "a Card that Conductor holds no Facts of gets 404", %{tech_lead: tech_lead} do
      card = "conductor##{System.unique_integer([:positive])}"

      assert %{"error" => "not_found", "reason" => reason} =
               json_response(run_again(tech_lead, %{card: card, check: "CIGreen"}), 404)

      assert reason == "Conductor holds no Facts of #{card}"
    end

    test "a request with no Card or no Check names the parameters", %{tech_lead: tech_lead} do
      for params <- [
            %{},
            %{card: "conductor#1"},
            %{check: "CIGreen"},
            %{card: 1, check: "CIGreen"}
          ] do
        assert json_response(run_again(tech_lead, params), 422)["reason"] =~
                 "needs the parameters card, as <repo>#<n>, and check"
      end
    end
  end

  describe "the start of a TechLead session" do
    test "the TechLead gets the Command and each Check it can run again; an Engineer gets its own task",
         %{
           tech_lead: tech_lead
         } do
      assert %{
               "hookSpecificOutput" => %{
                 "hookEventName" => "SessionStart",
                 "additionalContext" => text
               }
             } = json_response(post_json(tech_lead, "/api/hooks/session_start", %{}), 200)

      # conductor#311: the TechLead calls the Command as a tool, and its prompt names no route of the API.
      # conductor#595: the text of the tool itself says how to use it, so the prompt names it once, with the Checks.
      assert text =~ "The Checks that you can run again with `run_check_again`:"
      refute text =~ "/api/"

      for name <- ["CodeReviewPassed", "CIGreen", "PullRequestMerged"],
          do: assert(text =~ "- `#{name}`")

      card = card_in("Build")
      engineer = as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card))

      # An Engineer's session start writes its settings (conductor#126), and gives it its own task, not the Checks
      # (conductor#81).
      assert %{"hookSpecificOutput" => %{"additionalContext" => own}} =
               json_response(post_json(engineer, "/api/hooks/session_start", %{}), 200)

      assert own =~ "You are the Engineer of Card #{card}."
      refute own =~ "run_check_again"
    end

    test "the TechLead's settings run the hook at the start of its session, and Claude Code reads its text" do
      tmp = Path.join(System.tmp_dir!(), "conductor-204-#{System.unique_integer([:positive])}")
      config = Application.fetch_env!(:conductor, ClaudeCode)
      server = start_supervised!(HookServer)

      on_exit(fn ->
        Application.put_env(:conductor, ClaudeCode, config)
        File.rm_rf!(tmp)
      end)

      Application.put_env(
        :conductor,
        ClaudeCode,
        Keyword.merge(config,
          folder: Path.join(tmp, "engineers"),
          api_urls: [HookServer.url(server)]
        )
      )

      # The Engineer's settings are in the home of its Card's Linux user (conductor#107).
      homes = TestSetup.card_users(tmp)
      _home = TestSetup.card_home(homes, "conductor#9")
      :ok = Tokens.write_tech_lead()
      assert ClaudeCode.write_settings(:tech_lead, [], []) == :ok
      assert ClaudeCode.write_settings("conductor#9", [], []) == :ok

      read = fn path ->
        Path.join([tmp, path, ".claude/settings.local.json"])
        |> File.read!()
        |> Jason.decode!()
      end

      # An Engineer's session gets the hook too, which writes its settings (conductor#126).
      assert Map.has_key?(read.("homes/card-conductor-9/conductor-9")["hooks"], "SessionStart")
      dir = Path.join([tmp, "engineers", "tech-lead"])

      [%{"hooks" => [%{"command" => command}]}] =
        read.("engineers/tech-lead")["hooks"]["SessionStart"]

      input = Path.join(dir, "hook-input.json")
      File.write!(input, ~s({"hook_event_name":"SessionStart","source":"startup"}))

      {out, 0} = System.cmd("sh", ["-c", command <> " < " <> input], cd: dir)

      assert %{"hookSpecificOutput" => %{"additionalContext" => text}} = Jason.decode!(out)
      assert text =~ "- `CodeReviewPassed`"
    end
  end
end
