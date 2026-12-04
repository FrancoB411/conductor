defmodule Conductor.Adapters.GitHost.GiteaPagesTest do
  # dendral/conductor#17 and #20: the Gitea module reads a Gitea list page by page. The cassettes were recorded with a
  # page size of 2. Contract level: CI replays each cassette with no network
  # (Conductor.Adapters.GitHost.Gitea.Cassette). Not async: the test sets the page size in the app's config
  # (Conductor.Adapters.GitHost.Gitea.Cassette.with_page_size/2).
  use ExUnit.Case, async: false

  import Conductor.Adapters.GitHost.Gitea.Cassette,
    only: [with_gitea_stub: 2, with_page_size: 2, requests: 1]

  alias Conductor.Adapters.GitHost.Gitea

  # dendral/conductor#160: the timeline of conductor#5 has 6 items, so with a page size of 2 the third page is full,
  # and Gitea answers the fourth, empty page with `null`.
  test "reads a Card's timeline page by page, and an empty page ends it" do
    with_page_size(2, fn ->
      with_gitea_stub("gitea_pull_request_pages", fn ->
        assert {:ok, %{number: 10, merged: true}} = Gitea.pull_request("conductor#5")
      end)
    end)

    pages =
      for {"GET", uri, _body} <- requests("gitea_pull_request_pages"), uri =~ "/timeline", do: uri

    assert length(pages) == 4
  end

  test "lists a column page by page, with the Cards of each repo of the org" do
    with_page_size(2, fn ->
      with_gitea_stub("gitea_cards_in_done_pages", fn ->
        assert {:ok, cards} = Gitea.cards_in("Done")
        assert "conductor#17" in cards and "app-template#23" in cards
        assert length(cards) == 9
      end)
    end)
  end
end
