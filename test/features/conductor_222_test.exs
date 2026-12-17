defmodule Conductor.Features.Conductor222Test do
  # dendral/conductor#222: a refusal by the AI Coding Tool's own guard (Claude Code's auto mode classifier) of a
  # command that the Card names becomes a Wait for the TechLead, so it never stops the Card in silence.
  #
  # The steps run the real hook: the ClaudeCode Adapter writes the settings of the Engineer's session, and the step
  # runs the PermissionDenied hook command of those settings, as Claude Code runs it after its classifier refuses a
  # tool call, with the hook input on stdin. The hook calls a real server of the Endpoint on a free port
  # (test/support/hook_server.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps change the app's config, and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-222.feature"
  import Conductor.Test.APIRequests, only: [card_in: 1]

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Clock
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.Engineers
  alias Conductor.Core.ToDo
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope
  alias Conductor.Test.CardText
  alias Conductor.Test.HookServer

  @line "- The Engineer installs the npm package `left-pad`, which pads the report's columns."
  @plan """
  - Test first: `test/features/conductor-1.feature`.
  #{@line}
  - `mix precommit` passes.
  """
  @command "npm install left-pad"
  @reason "[Undermining Oversight]"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    tmp = Path.join(System.tmp_dir!(), "conductor-222-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    config = Application.fetch_env!(:conductor, ClaudeCode)

    on_exit(fn ->
      Application.put_env(:conductor, ClaudeCode, config)
      File.rm_rf!(tmp)
    end)

    server = start_supervised!(HookServer)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.merge(config,
        folder: Path.join(tmp, "engineers"),
        api_urls: [HookServer.url(server)]
      )
    )

    {:ok, %{tmp: tmp, homes: TestSetup.card_users(tmp)}}
  end

  defgiven ~r/^a Card whose spec names a package to install\z/, _, %{homes: homes} do
    card = card_in("Build")

    :ok =
      StateKeeper.update(%Card{
        card: card,
        body: CardText.valid(put: %{"Implementation Plan" => @plan}),
        state: "open"
      })

    # The start fills the home of the Card's Linux user with its token and hook script (conductor#107).
    home = TestSetup.card_home(homes, card)
    :ok = ClaudeCode.write_settings(card, [], [])
    dir = Path.join(home, String.replace(card, "#", "-"))
    File.mkdir_p!(dir)
    settings = dir |> Path.join(".claude/settings.local.json") |> File.read!() |> Jason.decode!()
    {:ok, %{card: card, engineer: %{settings: settings, dir: dir}}}
  end

  defwhen ~r/^the AI Coding Tool refuses the install command\z/, _, %{engineer: engineer} do
    # The hook input of Claude Code's PermissionDenied hook, after its auto mode classifier refused the call.
    refusal = %{
      "permission_mode" => "auto",
      "tool_name" => "Bash",
      "tool_input" => %{"command" => @command, "description" => "Install left-pad"},
      "tool_use_id" => "toolu_01",
      "reason" => @reason,
      "cwd" => engineer.dir
    }

    assert HookServer.run_hook(engineer, refusal, "PermissionDenied") == {"", 0}

    # Two refusals of the same command in a row keep one Wait: the Engineer is stuck on the newest (conductor#512).
    assert HookServer.run_hook(engineer, refusal, "PermissionDenied") == {"", 0}
    :ok
  end

  defthen ~r/^Conductor records one Wait for the TechLead that quotes the refusal and the Card's line that names the package\z/,
          _,
          %{card: card} do
    # The Engineers Sensor finds the Card's session running, as it does at each Poller pass: the Stop reads the
    # refusal from the state of that session (conductor#512).
    session = "card-" <> String.replace(card, "#", "-")
    :ok = StateKeeper.update(%Engineers{engineers: [%Engineer{card: card, session: session}]})

    now = DateTime.add(DateTime.utc_now(), 60)
    :ok = StateKeeper.update_time(%Clock{now: now})

    # The TechLead's to-do list of this Card's open Stops. The step reads them alone, not the whole list: an open
    # `pull-request-unlinked` Stop of another test has no words yet, and its read raises (card 135 fixes it).
    assert {:ok, stops} = StateKeeper.stops_of(card)
    open = Enum.filter(stops, &(&1.ended_at == nil))
    assert [wait] = ToDo.for_role(open, :tech_lead, now)
    assert wait.cause == "guard-refused"
    assert wait.delayed_at == nil
    assert wait.text =~ @command
    assert wait.text =~ @reason
    assert wait.text =~ @line
  end
end
