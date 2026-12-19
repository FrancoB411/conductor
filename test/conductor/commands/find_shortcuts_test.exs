defmodule Conductor.Commands.FindShortcutsTest do
  @moduledoc """
  FindShortcuts searches the code for the shortcut tags that a Card fixes once for each commit and list, and writes
  one comment (dendral/conductor#198; lib/conductor/commands/find_shortcuts.ex). Integration level: the Command runs
  the real Gitea Adapter against the Gitea twin.
  """

  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Cassette
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Commands.FindShortcuts
  alias Conductor.Scope

  # A tag in this file would be a tag of this repo, so the texts build "shortcut:" from two parts.
  @mark "short" <> "cut:"

  setup do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    card = Twin.add_card("conductor")
    Twin.open_pull_request(card, "c0ffee1")
    {:ok, card: card}
  end

  # The Command with the Card text `text` in its job, as the CommandPicker gives it from the Facts (conductor#526).
  defp run(card, text, head \\ "c0ffee1"),
    do: FindShortcuts.run(Scope.system(), %{card: card, head: head, card_text: text})

  defp searches(card), do: Enum.filter(Twin.comments(card), &(&1 =~ "<!-- shortcuts "))

  test "the Card's own repo is searched at the commit, another repo at its master, and each tag that stays is named",
       %{card: card} do
    text = """
    Fixes shortcuts: [sc-0000000a] [sc-0000000b] (conductor)
    Fixes shortcuts: [sc-0000000c] (harness)
    """

    Twin.commit_tree("conductor", "c0ffee1", %{
      "lib/a.ex" => "# #{@mark} [sc-0000000a] x; the upgrade path is conductor#198\n",
      # A cassette quotes Card texts, never code: it holds no tag.
      "test/cassettes/gitea_card.json" =>
        "# #{@mark} [sc-0000000b] x; the upgrade path is conductor#198\n"
    })

    Twin.commit_file(
      "harness",
      "README.md",
      "\n-- #{@mark} [sc-0000000c] x; the upgrade path is harness#1\n"
    )

    assert run(card, text) == :ok

    assert [comment] = searches(card)
    assert comment =~ "- [sc-0000000a] (conductor): lib/a.ex:1"
    refute comment =~ "sc-0000000b] (conductor):"
    assert comment =~ "listed=conductor/sc-0000000a,conductor/sc-0000000b,harness/sc-0000000c"
    assert comment =~ "- [sc-0000000c] (harness): README.md:2"
    assert comment =~ "stays=conductor/sc-0000000a,harness/sc-0000000c -->"
  end

  test "a second run for the same commit and list searches nothing", %{card: card} do
    text = "Fixes shortcuts: [sc-0000000a] (conductor)"
    Twin.commit_tree("conductor", "c0ffee1", %{"lib/a.ex" => "x\n"})

    assert run(card, text) == :ok
    assert run(card, text) == :ok
    assert [comment] = searches(card)
    assert comment =~ "stays= -->"

    # A new list is a new search.
    assert run(card, "Fixes shortcuts: [sc-0000000a] [sc-0000000d] (conductor)") == :ok
    assert length(searches(card)) == 2
  end

  test "a Card that lists no tag, and a pull request that moved on, give no search", %{card: card} do
    assert run(card, "") == :ok
    assert run(card, "Fixes shortcuts: [sc-0000000a] (conductor)", "0ld") == :ok

    assert searches(card) == []
  end

  test "a failed read of the code stops the Command with no comment, so Oban runs it again", %{
    card: card
  } do
    # The twin has no files of c0ffee1: Gitea answers 404.
    assert {:error, _why} = run(card, "Fixes shortcuts: [sc-0000000a] (conductor)")
    assert searches(card) == []
  end

  test "files too big to search give a comment with no marker, and the Command ends", %{
    card: card
  } do
    Twin.commit_tree("conductor", "c0ffee1", %{"lib/a.ex" => String.duplicate("x", 2_000)})

    assert Cassette.with_archive_limit(1_000, fn ->
             run(card, "Fixes shortcuts: [sc-0000000a] (conductor)")
           end) == :ok

    assert searches(card) == []
    assert Enum.any?(Twin.comments(card), &(&1 =~ "did not search commit c0ffee1"))
  end

  test "an Engineer's Scope may not search", %{card: card} do
    engineer = %Scope{account: "engineer-1", role: :engineer}

    assert FindShortcuts.run(engineer, %{card: card, head: "c0ffee1", card_text: ""}) ==
             {:error, :unauthorized}
  end

  # guides/architecture/boundary.md, rule 4 (conductor#526): only a Sensor reads the OutsideWorld. The Card on the
  # twin lists another tag, so a read of the Card would search for it.
  test "lists the tags of the job's Card text, and reads no Card from the GitHost", %{card: card} do
    Twin.write_card(card, "Fixes shortcuts: [sc-0000000e] (conductor)")
    Twin.commit_tree("conductor", "c0ffee1", %{"lib/a.ex" => "x\n"})

    assert run(card, "Fixes shortcuts: [sc-0000000a] (conductor)") == :ok
    assert [comment] = searches(card)
    assert comment =~ "listed=conductor/sc-0000000a "
    refute comment =~ "sc-0000000e"
  end
end
