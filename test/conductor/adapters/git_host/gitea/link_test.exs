defmodule Conductor.Adapters.GitHost.Gitea.LinkTest do
  # dendral/conductor#160: the Gitea Adapter takes a Card's pull request from Gitea's own link, the `pull_ref` item of
  # the Card's timeline with `closes`, and from nothing else. The Gitea twin links each pull request by Gitea's rule.
  # Each test has its own test org, so the tests are async.
  use ExUnit.Case, async: true

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin

  setup do
    Twin.new_org()
    Twin.add_card()
    card = Twin.add_card()
    Twin.move(card, "Build")
    {:ok, card: card}
  end

  # conductor#740: the approval of a Card ends at a later move of a person, so the order and the account count.
  test "Many: the timeline holds the comments and the moves of the Card in order, each with its account",
       %{card: card} do
    :ok = Gitea.add_comment(card, "One.")
    :ok = Gitea.move(card, "Review")
    Twin.comment(card, "Two.", "the-owner")
    Twin.take_off_board(card)

    timeline = [
      %{by: "the-owner", comment: nil},
      %{by: "the-owner", comment: nil},
      %{by: "conductor", comment: "One."},
      %{by: "conductor", comment: nil},
      %{by: "the-owner", comment: "Two."},
      %{by: "the-owner", comment: nil}
    ]

    assert {:ok, %{number: nil, timeline: ^timeline}} = Gitea.pull_request(card)

    Twin.open_pull_request(card, "c0ffee1")
    assert {:ok, %{head: "c0ffee1", timeline: ^timeline}} = Gitea.pull_request(card)
  end

  # conductor#759: an add and a removal of a label both prove that the Card had it.
  test "Many: the timeline holds each add and each removal of a label, and a rename changes the older items",
       %{card: card} do
    Twin.label(card, "change/irreversible")
    :ok = Gitea.remove_label(card, "change/irreversible")

    timeline = [
      %{by: "the-owner", comment: nil},
      %{by: "the-owner", comment: nil},
      %{by: "the-owner", label: "change/irreversible"},
      %{by: "conductor", label: "change/irreversible"}
    ]

    assert {:ok, %{timeline: ^timeline}} = Gitea.pull_request(card)

    Twin.rename_label(card, "change/irreversible", "change/renamed")
    assert {:ok, %{timeline: renamed}} = Gitea.pull_request(card)
    assert for(%{label: label} <- renamed, do: label) == ["change/renamed", "change/renamed"]
  end

  test "Zero: a Card with no pull request has none", %{card: card} do
    assert {:ok, %{number: nil, unlinked: nil}} = Gitea.pull_request(card)
  end

  test "Interfaces: each form of Gitea's rule links, on any line and in any case", %{card: card} do
    for body <- ["Closes #2", "fixes: #2", "Work.\n\nRESOLVED #2", "Closes dendral/conductor#2"] do
      Twin.open_pull_request(card, "c0ffee1", [], body: body)
      assert {:ok, %{number: number, unlinked: nil}} = Gitea.pull_request(card), body
      assert number == Twin.pull_request(card).number
    end
  end

  test "Interfaces: `<repo>#<n>`, another Card's number and no keyword do not link", %{card: card} do
    for body <- ["Closes conductor#2", "Closes #1", "Work for #2"] do
      Twin.open_pull_request(card, "c0ffee1", [], body: body, branch: "other-branch")
      assert {:ok, %{number: nil, unlinked: nil}} = Gitea.pull_request(card), body
    end
  end

  test "Many: of two open linked pull requests, the one with the highest number counts", %{
    card: card
  } do
    Twin.open_pull_request(card, "c0ffee1")
    Twin.open_pull_request(card, "c0ffee2")

    assert {:ok, %{head: "c0ffee2"}} = Gitea.pull_request(card)
  end

  test "Many: an open linked pull request wins over a merged one", %{card: card} do
    Twin.open_pull_request(card, "c0ffee1")
    Twin.owner_merges(card)
    Twin.open_pull_request(card, "c0ffee2")

    assert {:ok, %{head: "c0ffee2", merged: false}} = Gitea.pull_request(card)
  end

  test "Many: of two merged linked pull requests, the one with the highest number counts", %{
    card: card
  } do
    Twin.open_pull_request(card, "c0ffee1")
    Twin.owner_merges(card)
    Twin.open_pull_request(card, "c0ffee2")
    Twin.owner_merges(card)

    assert {:ok, %{head: "c0ffee2", merged: true}} = Gitea.pull_request(card)
  end

  test "Exceptions: a closed pull request that is not merged does not count", %{card: card} do
    Twin.open_pull_request(card, "c0ffee1")
    Twin.close_pull_request(card)

    assert {:ok, %{number: nil, unlinked: nil}} = Gitea.pull_request(card)
  end

  test "Exceptions: a neutered link does not count, and the pull request on the branch is unlinked",
       %{card: card} do
    Twin.open_pull_request(card, "c0ffee1", [], body: "Closes #2", branch: "feature/2-work")
    Twin.edit_pull_body(card, "Closes conductor#2")

    number = Twin.pull_request(card).number

    assert {:ok, %{number: nil, head: nil, ci: nil, merged: false, unlinked: ^number}} =
             Gitea.pull_request(card)
  end

  test "Boundaries: the branch of Card 2 is `<any>/2-<any>` or `2-<any>`, not `12-` or `2x`", %{
    card: card
  } do
    for branch <- ["feature/12-work", "feature/2x", "my-2-work"] do
      Twin.open_pull_request(card, "c0ffee1", [], body: "Work.", branch: branch)
      assert {:ok, %{number: nil, unlinked: nil}} = Gitea.pull_request(card), branch
    end

    Twin.open_pull_request(card, "c0ffee1", [], body: "Work.", branch: "2-work")
    assert {:ok, %{unlinked: number}} = Gitea.pull_request(card)
    assert number == Twin.pull_request(card).number
  end

  test "Exceptions: a failed read of the open pull requests is an error of the Gitea Adapter", %{
    card: card
  } do
    Twin.fail(card, :pulls, 500)
    assert {:error, "Gitea answered 500: " <> _message} = Gitea.pull_request(card)
  end

  test "the merge merges the open pull request that Gitea links, and Gitea closes the Card", %{
    card: card
  } do
    Twin.open_pull_request(card, "c0ffee1", [],
      body: "Closes conductor#2",
      branch: "feature/2-work"
    )

    assert Gitea.merge(card, "c0ffee1") == {:error, {:no_pull_request, card}}

    Twin.open_pull_request(card, "c0ffee2")
    assert Gitea.merge(card, "c0ffee2") == :ok
    assert %{head: "c0ffee2", merged: true} = Twin.pull_request(card)
    assert Twin.state(card) == "closed"
  end
end
