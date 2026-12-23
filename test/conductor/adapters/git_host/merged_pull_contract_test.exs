defmodule Conductor.Adapters.GitHost.MergedPullContractTest do
  # dendral/conductor#307: the fake GitHost answers a merge and an update as the Gitea Adapter answers them over the
  # Gitea twin, for a merged pull request and for none. The twin's read of a merged pull request is kept the same as
  # Gitea's by the recorded answer test/cassettes/gitea_merge_no_open_pull.json (the twin contract, conductor_63_test).
  # Not async: the fake GitHost is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin

  setup do
    start_supervised!(Fake)
    Twin.new_org()
    card = Twin.add_card()
    Fake.add_card(card)
    {:ok, card: card}
  end

  test "a merged pull request: the merge and the update succeed, at any head", %{card: card} do
    Twin.open_pull_request(card, "c0ffee1")
    Twin.owner_merges(card)
    Fake.open_pull_request(card, "c0ffee1")
    Fake.owner_merges(card)

    for host <- [Gitea, Fake] do
      assert host.merge(card, "c0ffee1") == :ok, inspect(host)
      assert host.merge(card, "0ld") == :ok, inspect(host)
      assert host.update_branch(card) == :ok, inspect(host)
    end

    assert Fake.merges(card) == 0
  end

  # dendral/conductor#728
  test "a newer commit on the branch: the merge gives :head_moved with both commits", %{
    card: card
  } do
    Twin.open_pull_request(card, "c0ffee2")
    Fake.open_pull_request(card, "c0ffee2")

    for host <- [Gitea, Fake] do
      assert host.merge(card, "c0ffee1") == {:error, {:head_moved, "c0ffee1", "c0ffee2"}},
             inspect(host)
    end

    assert Fake.merges(card) == 0
  end

  test "no pull request: the merge and the update give :no_pull_request", %{card: card} do
    for host <- [Gitea, Fake] do
      assert host.merge(card, "c0ffee1") == {:error, {:no_pull_request, card}}, inspect(host)
      assert host.update_branch(card) == {:error, {:no_pull_request, card}}, inspect(host)
    end
  end

  test "a pull request closed with no merge counts as none", %{card: card} do
    Twin.open_pull_request(card, "c0ffee1")
    Twin.close_pull_request(card)

    assert Gitea.merge(card, "c0ffee1") == {:error, {:no_pull_request, card}}
    assert Gitea.update_branch(card) == {:error, {:no_pull_request, card}}
  end
end
