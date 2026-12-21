defmodule Conductor.Features.Conductor512Test do
  # dendral/conductor#512: a Card is stopped by a refusal of the AI Coding Tool's guard only while its Engineer is stuck
  # on it. Before it, dendral-dashboard#247 showed "refused by the AI Coding Tool's guard" for more than 3 hours after
  # its Engineer pushed a commit, and the refusal hid "No CI started on commit ... in time". The steps send the
  # refusal through the real API route with the Engineer's token, the other hooks as the hook script sends them, and
  # drive the real Gitea Adapter through the Gitea twin, as test/conductor/runtime/no_ci_started_test.exs does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper and the
  # test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-512.feature"

  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles

  @endpoint ConductorWeb.Endpoint

  @t0 ~U[2026-12-17 19:00:00Z]
  @line "- The Engineer installs the npm package `left-pad`."
  @commit "c00384a"

  # "No CI started after": 600 seconds when NO_CI_STARTED_AFTER is not set.
  @no_ci_started_after 600

  @ci_file """
  name: PR QA
  on: pull_request
  jobs:
    test:
      runs-on: ubuntu-latest
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    card = Twin.add_card()
    Twin.write_card(card, CardText.valid(put: %{"Implementation Plan" => @line}))
    Twin.move(card, "Build")
    tick(card)
    assert StateKeeperReads.walk(card).stage == :build
    {:ok, card: card}
  end

  # Scenario: The Engineer is stuck on a refusal

  defgiven ~r/^the guard refused a command that the Card names\z/, _, %{card: card} do
    HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go. <!-- from=tech-lead -->"})
    refuse(card, later(10))
    :ok
  end

  defwhen ~r/^the refusal is the Engineer's newest hook, or the Engineer ended its turn right after it\z/,
          _,
          %{card: card} do
    # The refusal is the newest hook.
    StopsPass.run(later(20))
    assert %Stop{cause: "guard-refused"} = open_stop(card)

    # The Engineer ends its turn right after the refusal, and Claude Code sends its idle notice a minute later.
    HookPass.send(card, "Stop", later(30), %{"last_assistant_message" => "The guard refused it."})

    HookPass.send(card, "Notification", later(90), %{
      "notification_type" => "idle_prompt",
      "message" => "Claude is waiting for your input"
    })

    StopsPass.run(later(3600))
    :ok
  end

  defthen ~r/^the Card is stopped with the cause guard-refused\z/, _, %{card: card} do
    # One Stop from the refusal on: the end of the turn and the idle notice keep it.
    assert [%Stop{cause: "guard-refused", ended_at: nil, began_at: began, text: text}] =
             stops(card)

    assert began == later(10)
    assert text =~ "npm install left-pad"
    assert text =~ @line
    :ok
  end

  # Scenario: The Engineer moves past the refusal

  defwhen ~r/^the Engineer's session sends any later hook, such as a new command\z/,
          _,
          %{card: card} do
    StopsPass.run(later(20))
    assert %Stop{cause: "guard-refused"} = open_stop(card)

    HookPass.send(card, "PreToolUse", later(40), %{
      "tool_name" => "Bash",
      "tool_input" => %{"command" => "npm install pad-left"}
    })

    StopsPass.run(later(50))
    :ok
  end

  defthen ~r/^the Card is not stopped for that refusal, and its state comes from the current Facts\z/,
          _,
          %{card: card} do
    # The Engineer works, so the Card has no Stop, and the refusal's Stop ended at the Clock Fact after the new hook.
    assert [%Stop{cause: "guard-refused", ended_at: ended, ended_by: "engineer"}] = stops(card)
    assert DateTime.compare(ended, later(50)) != :gt
    assert open_stop(card) == nil

    # The end of the Engineer's turn later gives the state of the current Facts: an idle Engineer of a Card in Build
    # with no pull request waits on a person, and no refusal comes back.
    HookPass.send(card, "Stop", later(60), %{"last_assistant_message" => "I used pad-left."})

    # The Board Poller reads the Card after the idle hook: before that read, the Engineer may have opened a pull
    # request, so the Card waits on no person yet (conductor#542).
    tick(card)
    StopsPass.run(later(3600))
    assert %Stop{cause: "tech-lead-decision", text: "I used pad-left."} = open_stop(card)
    refute Enum.any?(stops(card), &(&1.cause == "guard-refused" and &1.ended_at == nil))
    :ok
  end

  # Scenario: The true state shows after the Engineer moves on

  defgiven ~r/^the Engineer moved past a refusal and pushed a commit, and no CI started on that commit\z/,
           _,
           %{card: card} do
    HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go. <!-- from=tech-lead -->"})
    refuse(card, later(10))
    StopsPass.run(later(15))
    assert %Stop{cause: "guard-refused"} = open_stop(card)

    # The Engineer pushes: the repo's CI file at the base of the pull request requires one check, and Gitea starts
    # no CI on the commit.
    HookPass.send(card, "PreToolUse", later(20), %{
      "tool_name" => "Bash",
      "tool_input" => %{"command" => "git push"}
    })

    # Gitea saw the push at once: "No CI started after" runs from it (conductor#533).
    Twin.open_pull_request(card, @commit, [], at: later(20))
    [%{merge_base: base}] = Twin.pulls("conductor")
    Twin.commit_tree("conductor", base, %{".gitea/workflows/pr-qa.yml" => @ci_file})

    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    HookPass.send(card, "Stop", later(30), %{"last_assistant_message" => "Pushed."})
    tick(card)
    StopsPass.run(later(40))
    assert %Stop{cause: "ci-running"} = open_stop(card)
    :ok
  end

  defwhen ~r/^the start budget of CI passes\z/, _, _state do
    StopsPass.run(later(40 + @no_ci_started_after + 5))
    :ok
  end

  defthen ~r/^the Card shows "No CI started on commit <commit> in time"\z/, _, %{card: card} do
    assert %Stop{
             cause: "ci-running",
             text: "No CI started on commit " <> @commit <> " in time" <> _rest
           } =
             open_stop(card)

    :ok
  end

  # The guard of the Engineer of `card` refuses `npm install left-pad` at `at`: the hook script sends the
  # PermissionDenied hook to the API with the Engineer's token, after a Clock Fact at that time.
  defp refuse(card, at) do
    :ok = StopsPass.run(at)

    reply =
      build_conn()
      |> as(LinuxUserHeader.card_user(card), TokenFiles.engineer(card))
      |> put_req_header("content-type", "application/json")
      |> post(
        "/api/hooks/permission_denied",
        Jason.encode!(%{
          "hook_event_name" => "PermissionDenied",
          "tool_name" => "Bash",
          "tool_input" => %{
            "command" => "npm install left-pad",
            "description" => "Install left-pad"
          },
          "reason" => "[Undermining Oversight]"
        })
      )

    assert %{"recorded" => %{"hook" => "PermissionDenied"}} = json_response(reply, 200)
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp open_stop(card), do: Enum.find(stops(card), &(&1.ended_at == nil))

  defp later(seconds), do: DateTime.add(@t0, seconds)
end
