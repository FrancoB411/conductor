defmodule Conductor.Adapters.GitHost.Gitea.TwinTest do
  # dendral/conductor#63: the Gitea twin fails loud on a call it does not know, and fails on demand, so a test covers
  # what the Gitea Adapter does when a Gitea call fails. Each test has its own test org, so the tests are async.
  use ExUnit.Case, async: true

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin

  setup do
    Twin.new_org()
    card = Twin.add_card()
    Twin.open_pull_request(card, "c0ffee1")
    {:ok, %{card: card}}
  end

  test "a call the twin does not know answers 501, and the answer names the call" do
    response = Req.get!(Twin.url() <> "/api/v1/version", retry: false)

    assert response.status == 501
    assert response.body["message"] == "the Gitea twin has no route for GET /api/v1/version"
  end

  test "a failure on demand answers its status once, and the Gitea Adapter's error names it", %{
    card: card
  } do
    Twin.fail(card, :timeline, 500)
    assert {:error, "Gitea answered 500: " <> message} = Gitea.pull_request(card)

    assert message =~
             ~r{failed on demand: GET /api/v1/repos/dendral/conductor/issues/\d+/timeline}

    assert {:ok, %{head: "c0ffee1"}} = Gitea.pull_request(card)
  end

  test "a failure on demand of 404 on the CI result is an error of the Gitea Adapter", %{
    card: card
  } do
    Twin.fail(card, :status, 404)
    assert {:error, "Gitea answered 404: " <> _message} = Gitea.pull_request(card)
  end

  # conductor#171: the Gitea Adapter reads the state of the Card's issue from the twin, open and then closed.
  test "the Gitea Adapter reads the state of a Card's issue, open or closed", %{card: card} do
    assert {:ok, %{state: "open"}} = Gitea.card(card)
    Twin.close(card)
    assert {:ok, %{state: "closed"}} = Gitea.card(card)
  end

  test "a failure on demand hits only the Card's own repository", %{card: card} do
    other = Twin.add_card("other")
    Twin.fail(card, :labels, 500)

    assert Gitea.add_label(other, "Building") == :ok
    assert {:error, "Gitea answered 500: " <> _message} = Gitea.add_label(card, "Building")
  end

  # conductor#83: Gitea removes a label of an issue by its id, so the Adapter reads the issue's labels first.
  test "remove_label removes the label by its id, and sends no remove for a label the Card lacks",
       %{card: card} do
    Twin.label(card, "Building")
    Twin.label(card, "Delay")

    assert Gitea.remove_label(card, "Building") == :ok
    assert Twin.labels(card) == ["Delay"]

    Twin.fail(card, :remove_label, 500)
    assert Gitea.remove_label(card, "Building") == :ok
    assert {:error, "Gitea answered 500: " <> _message} = Gitea.remove_label(card, "Delay")
    assert Gitea.remove_label(card, "Delay") == :ok
    assert Twin.labels(card) == []
  end

  # conductor#122: a blocker in no column of the Board has no column and no time in it.
  test "column_since of a Card in no column gives nil for both", %{card: card} do
    Twin.take_off_board(card)
    assert Gitea.column_since(card) == {:ok, %{column: nil, since: nil}}
  end

  # conductor#308: the race of a merge moves master after the read of the pull request and before its merge, once. The
  # read before the merge sees a current branch; the merge gets Gitea's 409, and the read after it sees the branch
  # behind master, so the Gitea Adapter gives :behind_master.
  test "a merge that another merge passes in between moves master, and Gitea refuses it", %{
    card: card
  } do
    %{merge_base: base} = Twin.pull_request(card)
    Twin.race_merge(card)

    assert {:error, {:behind_master, "c0ffee1", "Gitea answered 409: " <> why}} =
             Gitea.merge(card, "c0ffee1")

    assert why =~ "The head branch is behind the base branch"
    assert %{merged: false, merge_base: ^base} = Twin.pull_request(card)
    assert Gitea.update_branch(card) == :ok
    assert Gitea.merge(card, Twin.pull_request(card).head) == :ok
  end

  test "a refusal with master in place is not :behind_master", %{card: card} do
    Twin.fail(card, :merge, 500)

    assert {:error, {:not_merged, "c0ffee1", "Gitea answered 500: " <> _why}} =
             Gitea.merge(card, "c0ffee1")
  end

  # conductor#728: the first read shows a newer commit, so the Adapter sends no merge: the failure on demand waits.
  test "a merge of an old commit sends no merge and gives :head_moved", %{card: card} do
    Twin.fail(card, :merge, 500)
    assert Gitea.merge(card, "0ld") == {:error, {:head_moved, "0ld", "c0ffee1"}}
    assert Twin.fault(card, :merge) == 500
  end

  # conductor#728: the branch moves between the two reads. It is behind master too, and the moved head wins: an update
  # would end the CI run of the new commit.
  test "a refused merge whose branch moved between the two reads gives :head_moved, not :behind_master",
       %{card: card} do
    Twin.move_master(card)
    Twin.race_push(card, "c0ffee2")

    assert Gitea.merge(card, "c0ffee1") == {:error, {:head_moved, "c0ffee1", "c0ffee2"}}
    assert %{merged: false, head: "c0ffee2"} = Twin.pull_request(card)
  end

  test "a refused merge whose second read fails gives the refusal", %{card: card} do
    Twin.race_push(card, "c0ffee2")
    Twin.fail_after(card, :timeline, 1, 500)

    assert {:error, {:not_merged, "c0ffee1", "Gitea answered 409: " <> _why}} =
             Gitea.merge(card, "c0ffee1")
  end
end
