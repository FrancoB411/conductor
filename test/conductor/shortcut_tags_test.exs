defmodule Conductor.ShortcutTagsTest do
  # The reader of the shortcut tags (conductor#119), in the process, so the coverage counts it. The scenarios of
  # test/features/conductor-119.feature run it through scripts/check-shortcut-tags.sh.
  # A tag in this file would be a tag of this repo, so the texts build "shortcut:" from two parts.
  use ExUnit.Case, async: true

  alias Conductor.ShortcutTags

  @moduletag :tmp_dir

  @mark "short" <> "cut:"
  @no_id "the shortcut tag has no id [sc-xxxxxxxx] after shortcut:"
  @no_card "the shortcut tag names no upgrade Card (the upgrade path is <repo>#<n>)"
  @passes "every shortcut tag has its id and its upgrade Card: "

  defp check(dir, files) do
    {_, 0} = System.cmd("git", ["init", "-q", dir])

    for {path, text} <- files do
      full = Path.join(dir, path)
      File.mkdir_p!(Path.dirname(full))
      File.write!(full, text)
      {_, 0} = System.cmd("git", ["add", path], cd: dir)
    end

    ShortcutTags.check(dir)
  end

  test "names each problem of each file, then counts the tags and the files", %{tmp_dir: tmp} do
    files = %{
      "lib/a.ex" => "# #{@mark} no id\n\n# #{@mark} [sc-0123abcd] no Card\n",
      "lib/b.ex" => "-- #{@mark} [sc-0123abce] x; the upgrade path is\n"
    }

    assert check(tmp, files) ==
             {1,
              [
                "lib/a.ex:1: " <> @no_id,
                "lib/a.ex:1: " <> @no_card,
                "lib/a.ex:3: " <> @no_card,
                "lib/b.ex:1: " <> @no_card,
                "shortcut tags that fail the form of guides/architecture/validation-and-review.md, section 6: " <>
                  "3, in 2 file(s)"
              ]}
  end

  test "reads a tag over the next lines of the same indent and mark", %{tmp_dir: tmp} do
    text =
      "x = 1\n  # #{@mark} [sc-12345678] one page; the upgrade path\n  # is conductor#9\n  y = 2\n"

    assert check(tmp, %{"lib/a.ex" => text}) == {0, [@passes <> "conductor#9"]}
  end

  test "takes the last Card that the upgrade path names", %{tmp_dir: tmp} do
    text = "// #{@mark} [sc-12345678] x; the upgrade path is after conductor#1, conductor#2\n"
    assert check(tmp, %{"lib/a.js" => text}) == {0, [@passes <> "conductor#2"]}
  end

  test "ends a tag in a doc at the end of the doc", %{tmp_dir: tmp} do
    doc_end = String.duplicate(~s("), 3)

    text =
      "  @moduledoc #{doc_end}\n  #{@mark} [sc-12345678] x; the upgrade path is\n  #{doc_end}\n  conductor#1\n"

    assert check(tmp, %{"lib/a.ex" => text}) == {1, ["lib/a.ex:2: " <> @no_card, count(1)]}
  end

  test "finds no tag in a line that quotes one", %{tmp_dir: tmp} do
    assert check(tmp, %{"docs/a.md" => "a doc that quotes `#{@mark} x` is no tag\n"}) ==
             {0, ["no shortcut tag"]}
  end

  test "reads no recorded answer of test/cassettes/ and no file that is no text", %{tmp_dir: tmp} do
    files = %{
      "test/cassettes/gitea.json" => "#{@mark} a Card text that quotes a tag\n",
      "logo.png" => <<255, 0>> <> "\n#{@mark} no id\n"
    }

    assert check(tmp, files) == {0, ["no shortcut tag"]}
  end

  test "reads no file that git tracks but the work tree lacks", %{tmp_dir: tmp} do
    {_, 0} = System.cmd("git", ["init", "-q", tmp])
    File.write!(Path.join(tmp, "gone.ex"), "# #{@mark} no id\n")
    {_, 0} = System.cmd("git", ["add", "gone.ex"], cd: tmp)
    File.rm!(Path.join(tmp, "gone.ex"))

    assert ShortcutTags.check(tmp) == {0, ["no shortcut tag"]}
  end

  test "fails when git cannot list the files", %{tmp_dir: tmp} do
    # A .git file that points to no repo: git stops at it, and never reads a repo around the temp folder.
    File.write!(Path.join(tmp, ".git"), "gitdir: #{Path.join(tmp, "no-repo")}\n")
    assert {1, ["git ls-files failed: " <> why]} = ShortcutTags.check(tmp)
    assert why =~ "not a git repository"
  end

  # conductor#198: the FindShortcuts Command reads the tags of the files of a commit by the same rule as the check.
  test "tags_in/1 gives each tag of the given files with its path, line, id and upgrade Card, by the rule of the check" do
    files = [
      {"lib/a.ex",
       "x\n  # #{@mark} [sc-0123abcd] one line;\n  # the upgrade path is conductor#198\n"},
      {"README.md", "A doc that quotes #{@mark} [sc-0000000a] later in a line.\n"},
      {"test/cassettes/gitea.json",
       "#{@mark} [sc-0000000b] x; the upgrade path is conductor#1\n"},
      {"logo.png", <<255, 0>> <> "\n#{@mark} [sc-0000000c]\n"}
    ]

    assert ShortcutTags.tags_in(files) == [
             %{path: "lib/a.ex", line: 2, id: "sc-0123abcd", upgrade_card: "conductor#198"}
           ]

    assert ShortcutTags.tags_in([]) == []
  end

  # conductor#311: each tag of that Card names its upgrade Card, conductor#271, on a later line of the tag, and
  # scripts/check-shortcut-tags.sh --card conductor#271 lists it there.
  test "each tag of conductor#311 names conductor#271 as its upgrade Card" do
    ids = ~w(sc-0b7c4e91 sc-5e2b9d14 sc-9d41a6c2)

    {out, 0} =
      System.cmd(Path.expand("scripts/check-shortcut-tags.sh"), ["--card", "conductor#271"])

    listed =
      for line <- String.split(out, "\n", trim: true),
          do: line |> String.split(": ") |> List.last()

    assert ids -- listed == []

    {out, 0} = System.cmd(Path.expand("scripts/check-shortcut-tags.sh"), [])
    assert out =~ "conductor#271"
  end

  test "fails a tag whose id an earlier tag holds", %{tmp_dir: tmp} do
    tag = "# #{@mark} [sc-12345678] x; the upgrade path is conductor#1\n"
    files = %{"lib/a.ex" => tag <> "\n" <> tag, "lib/b.ex" => tag}

    assert check(tmp, files) ==
             {1,
              [
                "lib/a.ex:3: the shortcut id sc-12345678 is also at lib/a.ex:1",
                "lib/b.ex:1: the shortcut id sc-12345678 is also at lib/a.ex:1",
                "shortcut tags that fail the form of guides/architecture/validation-and-review.md, section 6: " <>
                  "2, in 2 file(s)"
              ]}
  end

  test "card/2 lists each tag of one upgrade Card, and fails when no tag names it", %{
    tmp_dir: tmp
  } do
    files = %{
      "lib/a.ex" => "x\n# #{@mark} [sc-0000000a] x; the upgrade path is conductor#1\n",
      "lib/b.ex" => "# #{@mark} [sc-0000000b] x; the upgrade path is conductor#2\n"
    }

    check(tmp, files)
    assert ShortcutTags.card(tmp, "conductor#1") == {0, ["lib/a.ex:2: sc-0000000a"]}

    assert ShortcutTags.card(tmp, "conductor#3") ==
             {1, ["no shortcut tag names the upgrade Card conductor#3"]}
  end

  test "card/2 fails when git cannot list the files", %{tmp_dir: tmp} do
    File.write!(Path.join(tmp, ".git"), "gitdir: #{Path.join(tmp, "no-repo")}\n")
    assert {1, ["git ls-files failed: " <> _]} = ShortcutTags.card(tmp, "conductor#1")
  end

  defp count(n),
    do:
      "shortcut tags that fail the form of guides/architecture/validation-and-review.md, section 6: #{n}, in 1 file(s)"
end
