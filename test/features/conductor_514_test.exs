defmodule Conductor.Features.Conductor514Test do
  # dendral/conductor#514: each merged Card shows whether its smoke tests pass on master, with the Check Shipped, which
  # only warns: it never keeps a Card out of Done. It drives the real Gitea Adapter through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex): the GitHost Sensor reads the merge commit and its statuses, the
  # walk runs Shipped, and ObanUniqueJob posts `conductor/Shipped` on the merge commit and the warning on the Card. The
  # Owner reads the Card and runs the Check again through the real Endpoint.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-514.feature"

  import Conductor.Test.APIRequests, only: [as: 3]
  import Phoenix.ConnTest

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText
  alias Conductor.Test.LinuxUserHeader

  @endpoint ConductorWeb.Endpoint

  # The smoke test that `dendral infra apply` posts on the merge commit on master.
  @smoke "verify-activepieces"

  # A Card whose Definition of Done names a smoke test, and one whose does not.
  @smoke_text CardText.valid(
                put: %{
                  "Success Criteria" =>
                    "- The page answers. Test: unit\n- Activepieces runs live. Test: smoke"
                }
              )
  @plain_text CardText.valid(put: %{"Success Criteria" => "- The page answers. Test: unit"})

  # The Owner merges before Conductor reads the green pull request, so no code review runs and no Engineer starts.
  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    # The API reads the time from the StateKeeper (conductor#126).
    Conductor.Test.APIRequests.clock_fact()
  end

  # Scenario: The smoke tests pass

  defgiven ~r/^a merged Card whose merge commit has a green smoke status on master\z/, _, _ do
    card = merged_card(@smoke_text)
    Twin.post_merge_status(card, @smoke, "success")
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor runs the Check Shipped\z/, _, %{card: card} do
    tick(card)
    {:ok, %{}}
  end

  defthen ~r/^the Check passes and the Card shows Shipped\z/, _, %{card: card} do
    assert Twin.merge_statuses(card)["conductor/Shipped"] == "success"
    assert %{"result" => "pass", "pill" => "Shipped"} = read_card(card)["shipped"]
    assert StateKeeperReads.stage(card) == :done
  end

  # Scenario: The smoke tests fail

  defgiven ~r/^a merged Card whose merge commit has a red smoke status on master\z/, _, _ do
    card = merged_card(@smoke_text)
    Twin.post_merge_status(card, @smoke, "failure")
    {:ok, %{card: card}}
  end

  defthen ~r/^Conductor posts a warning on the Card that names the failed job, and the Card still moves to Done\z/,
          _,
          %{card: card} do
    assert Twin.merge_statuses(card)["conductor/Shipped"] == "failure"
    assert [warning] = Enum.filter(Twin.comments(card), &(&1 =~ "Shipped failed"))
    assert warning =~ "`#{@smoke}`"
    assert warning =~ "merge-c0ffee1"

    # A second read of the same red merge commit writes no second warning.
    tick(card)
    assert [_one] = Enum.filter(Twin.comments(card), &(&1 =~ "Shipped failed"))

    assert StateKeeperReads.stage(card) == :done
    assert Twin.column(card) == "Done"
    assert %{"result" => "fail"} = read_card(card)["shipped"]
  end

  # Scenario: The smoke tests have not run yet

  defgiven ~r/^a merged Card whose merge commit has a pending smoke status, or none\z/, _, _ do
    {:ok, %{card: merged_card(@smoke_text)}}
  end

  defthen ~r/^the Card shows the Lane pill "Deploying", and the Owner can run the Check again with run_check_again\z/,
          _,
          %{card: card} do
    assert %{"result" => "wait", "pill" => "Deploying"} = read_card(card)["shipped"]
    assert Twin.merge_statuses(card)["conductor/Shipped"] == "pending"
    assert StateKeeperReads.stage(card) == :done

    # The smoke test reports after the merge. No Sensor reads a Card in Done, so the Owner's request reads it again.
    Twin.post_merge_status(card, @smoke, "success")
    assert %{"ran_again" => "Shipped"} = run_check_again(card)
    Oban.drain_queue(queue: :default)

    assert %{"result" => "pass", "pill" => "Shipped"} = read_card(card)["shipped"]
    assert Twin.merge_statuses(card)["conductor/Shipped"] == "success"
  end

  # Scenario: A Card with no smoke line

  defgiven ~r/^a merged Card whose Definition of Done has no "Test: smoke" line\z/, _, _ do
    # A red status on master that is no smoke test of this Card changes nothing.
    card = merged_card(@plain_text)
    Twin.post_merge_status(card, @smoke, "failure")
    {:ok, %{card: card}}
  end

  defthen ~r/^the Check passes at once\z/, _, %{card: card} do
    assert %{"result" => "pass", "pill" => "Shipped"} = read_card(card)["shipped"]
    assert Twin.merge_statuses(card)["conductor/Shipped"] == "success"
    assert Enum.filter(Twin.comments(card), &(&1 =~ "Shipped failed")) == []
  end

  # A Card with the text `text` in Build whose pull request at c0ffee1 passed CI, and which the Owner merged.
  defp merged_card(text) do
    card = Twin.add_card("shipped-#{System.unique_integer([:positive])}")
    Twin.write_card(card, text)
    Twin.move(card, "Build")
    tick(card)
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.ci(card, "success")
    Twin.owner_merges(card)
    card
  end

  defp read_card(card) do
    build_conn()
    |> as(LinuxUserHeader.owner(), nil)
    |> get("/api/queries/card", %{"card" => card})
    |> json_response(200)
  end

  defp run_check_again(card) do
    build_conn()
    |> as(LinuxUserHeader.owner(), nil)
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> post("/api/commands/run_check_again", Jason.encode!(%{card: card, check: "Shipped"}))
    |> json_response(202)
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end
