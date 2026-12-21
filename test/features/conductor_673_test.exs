defmodule Conductor.Features.Conductor673Test do
  # dendral/conductor#673: Conductor names a required check "No CI started" only when CI stopped. While a required
  # check of the newest commit runs, no check of the commit is "No CI started". Else "No CI started after" runs from
  # the later of the push and the newest end of a required check, so a job that waits its turn after the others end
  # gets its full wait.
  # Each scenario drives the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex),
  # as the tests of conductor#122 and conductor#531 do. Step patterns end with \z, never a dollar sign: Gitea's fill
  # changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper and the
  # test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-673.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Stops, as: Rules
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Test.CardText

  @t0 ~U[2026-12-21 07:00:00Z]

  # The time Conductor walks the Card: 15 minutes after @t0. "No CI started after" is 600 seconds when
  # NO_CI_STARTED_AFTER is not set.
  @now DateTime.add(@t0, 15 * 60)

  # The shape of `.gitea/workflows/pr-qa.yml`: e2e needs laws and suite. Gitea gives e2e no status until both end and
  # a runner takes it.
  @ci_file """
  name: PR QA
  on: pull_request
  jobs:
    laws:
      runs-on: ubuntu-latest
    suite:
      runs-on: ubuntu-latest
    e2e:
      runs-on: ubuntu-latest
      needs: [laws, suite]
  """

  @laws "PR QA / laws (pull_request)"
  @suite "PR QA / suite (pull_request)"
  @e2e "PR QA / e2e (pull_request)"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    :ok
  end

  defgiven ~r/^a pull request whose newest commit was pushed 15 minutes ago\z/, _, _ do
    {:ok, %{card: card_pushed_at(@t0)}}
  end

  # Scenario: The e2e job waits behind the other jobs of a running run

  defgiven ~r/^its required checks laws and suite still run, and its required check e2e has no status\z/,
           _,
           %{card: card} do
    post(card, @laws, "pending", @t0)
    post(card, @suite, "pending", @t0)
    :ok
  end

  defwhen ~r/^Conductor walks the Card\z/, _, %{card: card} do
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed."})
    tick(card)
    StopsPass.run(DateTime.add(@t0, 10))
    StopsPass.run(@now)
    :ok
  end

  defthen ~r/^the Card has a ci-running Stop that CI ends\z/, _, %{card: card} do
    assert %Stop{cause: "ci-running"} = stop = open_stop(card)
    assert Rules.ender(%{cause: stop.cause, text: stop.text}) == "ci"
    :ok
  end

  defthen ~r/^its text does not say "No CI started"\z/, _, %{card: card} do
    refute open_stop(card).text =~ "No CI started"
    :ok
  end

  # Scenario: CI really stopped

  defgiven ~r/^no required check of the commit has a status\z/, _, %{card: card} do
    assert Twin.statuses(card) == %{}
    :ok
  end

  defthen ~r/^the Stop says "No CI started on commit" and names each required check\z/,
          _,
          %{card: card} do
    assert %Stop{cause: "ci-running", text: "No CI started on commit" <> _rest = text} =
             open_stop(card)

    for check <- [@laws, @suite, @e2e], do: assert(text =~ check)
    :ok
  end

  defthen ~r/^the TechLead ends the Stop\z/, _, %{card: card} do
    stop = open_stop(card)
    assert Rules.ender(%{cause: stop.cause, text: stop.text}) == "tech-lead"
    :ok
  end

  # Scenario: One check never starts after the others end

  # The push came 5 minutes before the checks ended, so the wait from the push alone passed earlier.
  defgiven ~r/^every other required check of the newest commit ended 15 minutes ago\z/, _, _ do
    card = card_pushed_at(DateTime.add(@t0, -5 * 60))
    post(card, @laws, "success", @t0)
    post(card, @suite, "success", @t0)
    {:ok, %{card: card}}
  end

  defgiven ~r/^the required check e2e has no status\z/, _, %{card: card} do
    refute Map.has_key?(Twin.statuses(card), @e2e)
    :ok
  end

  defthen ~r/^the Stop says "No CI started on commit" and names e2e\z/, _, %{card: card} do
    assert %Stop{cause: "ci-running", text: "No CI started on commit" <> _rest = text} =
             open_stop(card)

    assert text =~ @e2e
    refute text =~ @laws
    :ok
  end

  # A Card in Build of a repo of its own, with a pull request whose newest commit Gitea saw pushed at `at`, and the CI
  # file @ci_file at the base of the pull request.
  defp card_pushed_at(at) do
    card = Twin.add_card("ci-#{System.unique_integer([:positive])}")
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)

    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"], at: at)
    [%{merge_base: base}] = Twin.pulls(repo(card))
    Twin.commit_tree(repo(card), base, %{".gitea/workflows/pr-qa.yml" => @ci_file})
    card
  end

  # A Gitea Actions job posts the status `context` with the state `state` on the newest commit, at `at`.
  defp post(card, context, state, at) do
    org = Application.fetch_env!(:conductor, Gitea)[:org]
    url = "/#{org}/#{repo(card)}/actions/runs/7/jobs/#{System.unique_integer([:positive])}"
    Twin.post_status(card, context, state, url, at: at)
  end

  defp repo(card), do: card |> String.split("#") |> hd()

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end

  # The Card's open Stop.
  defp open_stop(card) do
    {:ok, stops} = Stops.of_card(card)
    assert [stop] = Enum.filter(stops, &is_nil(&1.ended_at))
    stop
  end
end
