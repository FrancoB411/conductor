defmodule Conductor.Inputs.Sensors.GitHost.LabelHistoryTest do
  # dendral/conductor#759: the GitHost Sensor reads the label changes of a Card from the timeline that it reads already,
  # so a Card whose Irreversible label went off costs no more Git host calls than a Card that never had it. Each call is
  # one HTTP request of the real Gitea Adapter to the Gitea twin.
  # Not async: the test names the Gitea module as the GitHost Adapter in the app's config.
  use Conductor.DataCase, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors.GitHost
  alias Conductor.StateKeeperReads

  setup do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    test = self()
    id = {__MODULE__, make_ref()}
    :telemetry.attach(id, [:finch, :request, :start], &__MODULE__.sent/4, test)
    on_exit(fn -> :telemetry.detach(id) end)
  end

  def sent(_event, _measurements, %{request: request}, test),
    do: send(test, {:call, request.method, request.path})

  test "a read of a Card whose Irreversible label went off makes the calls of a Card that never had it" do
    never = card()
    off = card()
    Twin.label(off, "change/irreversible")
    :ok = Gitea.remove_label(off, "change/irreversible")

    assert calls(off) == calls(never)
    assert %{irreversible: true} = StateKeeperReads.facts(off)
    refute Map.has_key?(StateKeeperReads.facts(never), :irreversible)
  end

  defp card do
    card = Twin.add_card("label-history-#{System.unique_integer([:positive])}")
    Twin.open_pull_request(card, "a000001", ["lib/report.ex"])
    Twin.ci(card, "success")
    card
  end

  # The calls of one read of `card` by the Sensor, in order, with the name of its repo taken out.
  defp calls(card) do
    [repo, _number] = String.split(card, "#")
    drain()
    :ok = GitHost.read(card)
    calls = for {method, path} <- drain(), do: {method, String.replace(path, repo, "repo")}
    assert Enum.any?(calls, fn {_method, path} -> path =~ "/timeline" end)
    calls
  end

  defp drain do
    receive do
      {:call, method, path} -> [{method, path} | drain()]
    after
      0 -> []
    end
  end
end
