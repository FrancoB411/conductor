defmodule Conductor.Adapters.GitHost.GiteaTest do
  # dendral/conductor#17: the Gitea module reads recorded real Gitea answers (test/cassettes/gitea_*.json) correctly.
  # Contract level: CI replays each cassette with no network (Conductor.GiteaCassette).
  use ExUnit.Case, async: true

  import Conductor.GiteaCassette, only: [with_cassette: 2, requests: 1, read: 1]

  alias Conductor.Adapters.GitHost.Gitea

  test "reads the column of a Card from the columns of the Conductor project" do
    with_cassette("gitea_column_build", fn plug ->
      assert Gitea.column("conductor#17", plug: plug) == {:ok, "Build"}
    end)
  end

  test "a Card in no column of the Conductor project is not in the project" do
    with_cassette("gitea_merge_other_project", fn plug ->
      assert Gitea.column("harness#564", plug: plug) == {:error, :not_in_project}
    end)
  end

  test "reads the merged pull request whose first line closes the Card, with the CI result of its newest commit" do
    with_cassette("gitea_pull_request_merged", fn plug ->
      assert Gitea.pull_request("conductor#15", plug: plug) ==
               {:ok,
                %{
                  number: 16,
                  head: "5f2993ba3c06477a55c7603467fdb48cdcbd599f",
                  ci: "success",
                  merged: true
                }}
    end)
  end

  test "a Card that no pull request closes has no pull request" do
    with_cassette("gitea_pull_request_none", fn plug ->
      assert Gitea.pull_request("conductor#11", plug: plug) == {:ok, nil}
    end)
  end

  test "reads a list page by page until it finds the pull request" do
    with_cassette("gitea_pull_request_pages", fn plug ->
      assert {:ok, %{number: 10, merged: true}} =
               Gitea.pull_request("conductor#5", plug: plug, page_size: 2)
    end)

    assert Enum.any?(requests("gitea_pull_request_pages"), &(elem(&1, 1) =~ "/pulls")) and
             length(requests("gitea_pull_request_pages")) > 3
  end

  test "a Gitea answer other than 200 is an error that names it" do
    with_cassette("gitea_pull_request_unknown_repo", fn plug ->
      assert {:error, "Gitea answered 404: " <> _message} =
               Gitea.pull_request("nosuchrepo#1", plug: plug)
    end)
  end

  test "the merge merges nothing for a Card of the project with no open pull request" do
    with_cassette("gitea_merge_no_open_pull", fn plug ->
      assert Gitea.merge("conductor#15", "c0ffee1", plug: plug) ==
               {:error, {:not_merged, "c0ffee1", "conductor#15 has no open pull request"}}
    end)

    assert Enum.all?(requests("gitea_merge_no_open_pull"), &(elem(&1, 0) == "GET"))
  end

  # dendral/conductor#19: both merges were recorded with the reviewer's token on throwaway pull request 28, from
  # cassette-branch into cassette-master: first at the older commit A, then at the newest commit B.

  test "the merge at the newest commit merges the pull request" do
    with_cassette("gitea_merge_ok", fn plug ->
      assert Gitea.merge("conductor#19", "5205e8906b63c4551aeb9e66f3b859d61f3328dc", plug: plug) ==
               :ok
    end)

    assert [{"POST", uri, body}] =
             Enum.filter(requests("gitea_merge_ok"), &(elem(&1, 0) == "POST"))

    assert uri =~ ~r{/repos/dendral/conductor/pulls/28/merge\z}

    assert body == %{
             "Do" => "merge",
             "head_commit_id" => "5205e8906b63c4551aeb9e66f3b859d61f3328dc"
           }
  end

  test "Gitea refuses the merge at an older commit for the head check, and the error names the commit" do
    head = "38a5192f982212e484690d5bd62198d082f2393a"

    with_cassette("gitea_merge_refused_head", fn plug ->
      assert {:error, {:not_merged, ^head, "Gitea answered 409: " <> why}} =
               Gitea.merge("conductor#19", head, plug: plug)

      assert why =~ "head out of date"
    end)

    assert [{"POST", _uri, %{"head_commit_id" => ^head}}] =
             Enum.filter(requests("gitea_merge_refused_head"), &(elem(&1, 0) == "POST"))
  end

  # dendral/conductor#20: the board reconcile lists the Cards of a column, labels a Card and moves it. The label and
  # the move were recorded on conductor#21, a throwaway issue on the Conductor board, which was taken off the board and
  # closed after the recording.

  test "lists the Cards of one column of the Conductor project" do
    with_cassette("gitea_cards_in_build", fn plug ->
      assert Gitea.cards_in("Build", plug: plug) == {:ok, ["conductor#20"]}
    end)
  end

  test "lists a column page by page, with the Cards of each repo of the org" do
    with_cassette("gitea_cards_in_done_pages", fn plug ->
      assert {:ok, cards} = Gitea.cards_in("Done", plug: plug, page_size: 2)
      assert "conductor#17" in cards and "app-template#23" in cards
      assert length(cards) == 9
    end)
  end

  test "a column the Conductor project does not have is an error that names it" do
    with_cassette("gitea_cards_in_build", fn plug ->
      assert Gitea.cards_in("Ready", plug: plug) == {:error, {:no_column, "Ready"}}
    end)
  end

  test "adds the Building label to a Card by the label's name" do
    with_cassette("gitea_add_label", fn plug ->
      assert Gitea.add_label("conductor#21", "Building", plug: plug) == :ok
    end)

    assert [{"POST", uri, %{"labels" => ["Building"]}}] = requests("gitea_add_label")
    assert uri =~ ~r{/repos/dendral/conductor/issues/21/labels\z}
  end

  test "moves a Card into a column by the global id of its issue" do
    with_cassette("gitea_move", fn plug ->
      assert Gitea.move("conductor#21", "Build", plug: plug) == :ok
    end)

    assert [{"POST", uri, %{"column_id" => 22}}] =
             Enum.filter(requests("gitea_move"), &(elem(&1, 0) == "POST"))

    assert uri =~ ~r{/orgs/dendral/projects/5/issues/2305/move\z}
  end

  test "sends no move for a Card in the column already" do
    with_cassette("gitea_move_same_column", fn plug ->
      assert Gitea.move("conductor#20", "Build", plug: plug) == :ok
    end)

    assert Enum.all?(requests("gitea_move_same_column"), &(elem(&1, 0) == "GET"))
  end

  test "moves nothing for a Card of another project, and the error names the project" do
    with_cassette("gitea_merge_other_project", fn plug ->
      assert Gitea.move("harness#564", "Done", plug: plug) ==
               {:error, {:not_in_project, "Conductor"}}
    end)
  end

  test "no cassette holds a token, an Authorization header or an email address other than the filter's" do
    for path <- Path.wildcard("test/cassettes/*.json") do
      name = Path.basename(path, ".json")
      text = File.read!(path)

      for %{"request" => request} <- read(name)["interactions"],
          do:
            refute(
              Map.has_key?(request["headers"], "authorization"),
              "#{path} holds an Authorization header"
            )

      refute text =~ ~r/token=(?!<REDACTED>)\w/, "#{path} holds a token"

      assert Enum.uniq(Regex.scan(~r/[\w.+-]+@[\w-]+(?:\.[\w-]+)+/, text)) --
               [["user@example.com"]] == [],
             path
    end
  end
end
