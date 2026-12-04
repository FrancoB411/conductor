defmodule Mix.Tasks.Conductor.RepairLinksTest do
  # dendral/conductor#160: the one-time repair closes only the open Cards with a merged pull request on their branch
  # that Gitea does not link, writes one comment on each, lists each open pull request that Gitea does not link, and a
  # second run changes nothing. It drives the real Gitea Adapter through the Gitea twin.
  # Not async: the test names the Gitea module as the GitHost Adapter in the app's config, and sets the Mix shell.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Mix.Tasks.Conductor.RepairLinks

  setup do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    shell = Mix.shell()
    Mix.shell(Mix.Shell.Process)
    on_exit(fn -> Mix.shell(shell) end)
    :ok
  end

  test "closes each Card whose merged pull request Gitea does not link, once, and lists the open ones" do
    # A Card in Build whose merged pull request said `Closes conductor#<n>`.
    lost = Twin.add_card()
    Twin.move(lost, "Build")
    Twin.open_pull_request(lost, "c0ffee1", [], body: "Closes #{lost}", branch: branch(lost))
    Twin.owner_merges(lost)

    # A Card in no column of the Board, and one in another repo, each with the same lost link.
    off_board = Twin.add_card()
    Twin.take_off_board(off_board)
    Twin.open_pull_request(off_board, "c0ffee2", [], body: "Work.", branch: branch(off_board))
    Twin.owner_merges(off_board)
    guides = Twin.add_card("guides")

    Twin.open_pull_request(guides, "c0ffee3", [],
      body: "Work.",
      branch: number(guides) <> "-guides"
    )

    Twin.owner_merges(guides)

    # A Card whose open pull request Gitea links, one whose open pull request it does not, and one with none.
    linked = Twin.add_card()
    Twin.open_pull_request(linked, "c0ffee4")
    unlinked = Twin.add_card()

    Twin.open_pull_request(unlinked, "c0ffee5", [],
      body: "Closes #{unlinked}",
      branch: branch(unlinked)
    )

    idle = Twin.add_card()
    report = Twin.add_card()

    assert RepairLinks.run(["--report", report]) == :ok

    for card <- [lost, off_board, guides] do
      assert Twin.state(card) == "closed", card
      assert Twin.column(card) == "Done", card
      assert [comment] = Twin.comments(card)

      assert comment =~
               "Pull request ##{Twin.pull_request(card).number} on this Card's branch is merged"
    end

    for card <- [linked, unlinked, idle] do
      assert {Twin.state(card), Twin.column(card), Twin.comments(card)} == {"open", "Draft", []},
             card
    end

    assert [result] = Twin.comments(report)
    assert result =~ "- #{lost}: pull request #"
    assert result =~ "- #{unlinked}: pull request ##{Twin.pull_request(unlinked).number}"
    assert_received {:mix_shell, :info, [^result]}

    # A second run changes nothing, and closes nothing.
    assert RepairLinks.run([]) == :ok
    assert Enum.map([lost, off_board, guides], &length(Twin.comments(&1))) == [1, 1, 1]
    assert_received {:mix_shell, :info, [second]}

    assert second =~
             "Cards closed, each with a merged pull request on its branch that Gitea did not link:\n- none"
  end

  defp branch(card), do: "feature/#{number(card)}-work"
  defp number(card), do: card |> String.split("#") |> List.last()
end
