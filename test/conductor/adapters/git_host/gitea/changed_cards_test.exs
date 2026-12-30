defmodule Conductor.Adapters.GitHost.Gitea.ChangedCardsTest do
  # dendral/conductor#797: the Gitea module gives the Cards that changed since a time. The first test replays real
  # answers of Gitea 28.3.0. The others run over the Gitea twin.
  # Not async: one test changes the page size in the app's config.
  use ExUnit.Case, async: false

  import Conductor.Adapters.GitHost.Gitea.Cassette, only: [with_gitea_stub: 2, with_page_size: 2]

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions

  doctest Conductor.Adapters.GitHost.Gitea.Values

  setup do
    BoardActions.use_git_host(Gitea)
    :ok
  end

  # Recorded on Wed 2026-12-30 with no token, so Gitea gave only the one public repo of the org. The Engineer filed
  # conductor-landing-site#2 at 21:22:37 and #3 at 21:22:38, and linked #2 to #3 at 21:22:46. So the link gave both
  # Cards the new time, and the search from that same second gives both.
  test "Interfaces: the recorded search gives both Cards of a link, from the second of the link" do
    with_gitea_stub("gitea_changed_cards", fn ->
      linked_at = ~U[2026-12-30 21:22:46Z]
      assert {:ok, %{cards: cards, at: at}} = GitHost.changed_cards(linked_at)

      assert [
               %{card: "conductor-landing-site#3", updated_at: ^linked_at},
               %{card: "conductor-landing-site#2", updated_at: ^linked_at}
             ] = cards

      assert Enum.all?(cards, &(&1.open and &1.milestone == nil and &1.title =~ "Test"))
      assert DateTime.after?(at, linked_at)

      assert {:ok, [%{card: "conductor-landing-site#3", open: true}]} =
               GitHost.blockers("conductor-landing-site#2")
    end)
  end

  describe "on the twin" do
    setup do
      Twin.new_org()
      :ok
    end

    test "Zero: an org with no Card gives none, and the time of Gitea" do
      assert {:ok, %{cards: [], at: %DateTime{}}} = GitHost.changed_cards(nil)
    end

    test "nil gives every Card, open and closed, of each repo, with the id of its milestone" do
      open = Twin.put_card("conductor#7")
      closed = Twin.put_card("guides#3")
      Twin.hold_milestone("conductor", 29, "v0.3.0", [open])
      Twin.close(closed)

      assert {:ok, %{cards: cards}} = GitHost.changed_cards(nil)

      assert [
               %{card: ^open, title: "Card 7 of conductor", open: true, milestone: 29},
               %{card: ^closed, open: false, milestone: nil}
             ] = Enum.sort_by(cards, & &1.card)
    end

    # What the Engineer checked on the live Gitea: each of these changes shows in the search.
    for {change, both?} <- [
          {:depend, true},
          {:undepend, true},
          {:title, false},
          {:close, false},
          {:put_milestone, false},
          {:move, false}
        ] do
      test "the search gives a Card after the change #{change}" do
        [card, blocker] = for n <- 1..2, do: Twin.put_card("conductor##{n}")
        if unquote(change) == :undepend, do: Twin.depend(card, blocker)
        {:ok, %{at: before}} = GitHost.changed_cards(nil)

        args = %{
          depend: [card, blocker],
          undepend: [card, blocker],
          title: [card, "New"],
          close: [card],
          put_milestone: [card, "v0.3.0"],
          move: [card, "Build"]
        }

        apply(Twin, unquote(change), args[unquote(change)])
        {:ok, %{cards: cards}} = GitHost.changed_cards(before)

        assert Enum.sort(Enum.map(cards, & &1.card)) ==
                 if(unquote(both?), do: [card, blocker], else: [card])
      end
    end

    test "Many: the search reads each page, and stops after a page that is not full" do
      for n <- 1..5, do: Twin.put_card("conductor##{n}")

      with_page_size(2, fn ->
        {{:ok, %{cards: cards}}, requests} = Twin.requests(fn -> GitHost.changed_cards(nil) end)
        assert length(cards) == 5
        assert length(requests) == 3
      end)
    end

    test "Boundaries: an empty page after a full page ends the search" do
      cards = for n <- 1..4, do: Twin.put_card("conductor##{n}")

      with_page_size(2, fn ->
        {{:ok, %{cards: found}}, requests} = Twin.requests(fn -> GitHost.changed_cards(nil) end)
        assert Enum.sort(Enum.map(found, & &1.card)) == cards
        assert length(requests) == 3
      end)
    end

    # A search that went on would never end, and a search that stopped with no error would lose the later Cards.
    for page <- 1..2 do
      test "Exceptions: Gitea gives page #{page} again as the next page, and the search is an error" do
        for n <- 1..7, do: Twin.put_card("conductor##{n}")
        Twin.repeat_page(:search_issues, unquote(page))

        with_page_size(2, fn ->
          {answer, requests} = Twin.requests(fn -> GitHost.changed_cards(nil) end)
          assert {:error, why} = answer
          assert why =~ "Gitea repeated page #{unquote(page)} of "
          assert length(requests) == unquote(page) + 1
        end)
      end
    end

    test "Exceptions: a search that Gitea refuses is an error that names the answer" do
      Twin.fail_board(:search_issues, 500)
      assert {:error, "Gitea answered 500" <> _message} = GitHost.changed_cards(nil)
    end
  end
end
