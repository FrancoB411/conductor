defmodule Conductor.Features.Conductor134Test do
  # dendral/conductor#134: no test run starts the board Poller, so no Poller pass of the app writes Facts into a
  # scenario. An Engineer's shell inherits BOARD_POLLER_ENABLED=true from the running Conductor. Before this Card, a
  # local `mix test` then started the board Poller every 10 s, and a pass that came during the hand-over of the scenario
  # "The new copy knows every Card at once" (conductor#40) changed the Card's Facts, so the StateKeeper of Green gave a
  # wrong Stage. The When step loads the config of a test run, as `mix test` does, with the env of that shell.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: StartCommand.config/2 sets process-wide env vars.
  use Cabbage.Feature, async: false, file: "conductor-134.feature"

  alias Conductor.Inputs.PollerPass
  alias Conductor.Runtime.Poller
  alias Conductor.StartCommand

  # Scenario Outline: A local test run with BOARD_POLLER_ENABLED set starts no board Poller

  defgiven ~r/^a shell that sets BOARD_POLLER_ENABLED to true\z/, _, _state do
    {:ok, %{shell: %{"BOARD_POLLER_ENABLED" => "true"}}}
  end

  defwhen ~r/^an Engineer runs the tests in the (?<env>test|laws) env\z/, %{env: env}, %{
    shell: shell
  } do
    {:ok, %{config: StartCommand.config(shell, String.to_existing_atom(env))[Poller]}}
  end

  defthen ~r/^the app of that test run starts no board Poller\z/, _, %{config: config} do
    # The app starts the Poller of Poller.children/2 (lib/conductor/application.ex).
    assert Poller.children(&PollerPass.run/0, config) == []
    :ok
  end
end
