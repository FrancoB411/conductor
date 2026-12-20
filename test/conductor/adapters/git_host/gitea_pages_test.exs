defmodule Conductor.Adapters.GitHost.GiteaPagesTest do
  # dendral/conductor#17 and #20: the Gitea module reads a Gitea list page by page. The cassettes were recorded with a
  # page size of 2. Contract level: CI replays each cassette with no network
  # (Conductor.Adapters.GitHost.Gitea.Cassette). Not async: the test sets the page size in the app's config
  # (Conductor.Adapters.GitHost.Gitea.Cassette.with_page_size/2). The last test (conductor#505) takes the public url
  # out of that config, so it is here too.
  use ExUnit.Case, async: false

  import Conductor.Adapters.GitHost.Gitea.Cassette,
    only: [with_gitea_stub: 2, with_page_size: 2, with_archive_limit: 2, requests: 1]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.Gitea.Twin.Route
  alias Plug.Conn
  alias Req.Test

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

  # dendral/conductor#544: the commits of a pull request come page by page. With a page size of 2, the three commits
  # fill page 1, and page 2 holds the oldest, whose CI failed.
  test "page 2 of the commits: the failed commits hold the red commit of the second page" do
    Twin.new_org()
    card = Twin.add_card()
    Twin.open_pull_request(card, "c0ffee1")
    Twin.ci(card, "failure")
    Twin.push(card, "c0ffee2", "")
    Twin.ci(card, "success")
    Twin.push(card, "c0ffee3", "")
    Twin.ci(card, "failure")

    with_page_size(2, fn ->
      assert {:ok, %{failed: ["c0ffee1", "c0ffee3"]}} = Gitea.pull_request(card)
    end)
  end

  # dendral/conductor#198: the recorded archive of conductor's first commit holds more than 1,000 bytes of files, so
  # with that limit the read unpacks nothing.
  test "refuses an archive whose files hold more than the archive limit" do
    with_archive_limit(1_000, fn ->
      with_gitea_stub("gitea_archive", fn ->
        assert {:error, {:archive, {:too_big, bytes}}} =
                 Gitea.archive("conductor", "c563242bb2ca9de002dfa93d7f2b6d97fc5e6ec4")

        assert bytes > 1_000
      end)
    end)
  end

  # dendral/conductor#505: a Conductor with no public url of Gitea reaches Gitea at one address. Its requests name no
  # other host, and the links that it builds name the url of config.
  test "with no public url, the requests and the links name the url of config" do
    config = Application.fetch_env!(:conductor, Gitea)
    Application.put_env(:conductor, Gitea, Keyword.delete(config, :public_url))
    on_exit(fn -> Application.put_env(:conductor, Gitea, config) end)
    test = self()

    Test.stub(Gitea, fn conn ->
      send(test, {:proto, Conn.get_req_header(conn, "x-forwarded-proto")})
      Test.json(conn, %{"number" => 505, "state" => "open", "body" => ""})
    end)

    assert {:ok, _card} = Route.cassette(fn -> Gitea.card("conductor#505") end)
    assert_received {:proto, []}
    assert Gitea.card_link("conductor#505") == "#{config[:url]}/dendral/conductor/issues/505"
  end
end
