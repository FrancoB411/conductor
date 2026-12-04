defmodule Conductor.Adapters.GitHost.Gitea.CITest do
  # dendral/conductor#103: Gitea counts a `skipped` or a `warning` Gitea Actions job as passed, so the Gitea Adapter
  # reads both as `success`, and CIEnded ends. A failed job and a job with an error are both `failure`. The Gitea twin
  # answers the status of one Gitea Actions job. Each test has its own test org, so the tests are async.
  use ExUnit.Case, async: true

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Core.Lifecycle.CheckSteps.CIEnded

  test "a skipped or a warning Gitea Actions job is a passed check, so CI ends green" do
    Twin.new_org()

    for state <- ~w(skipped warning) do
      card = Twin.add_card()
      Twin.open_pull_request(card, "c0ffee1")
      Twin.ci(card, state)

      assert {:ok, %{ci: "success"} = pull_request} = Gitea.pull_request(card), state
      assert CIEnded.check(%{pull_request: pull_request}) == :pass
    end
  end

  test "a failed job or a job with an error is red CI, and the Gitea Adapter reads both as failure" do
    Twin.new_org()

    for state <- ~w(failure error) do
      card = Twin.add_card()
      Twin.open_pull_request(card, "c0ffee1")
      Twin.ci(card, state)

      assert {:ok, %{ci: "failure"}} = Gitea.pull_request(card), state
    end
  end
end
