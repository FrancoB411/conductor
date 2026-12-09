defmodule Conductor.RetiredWordsTest do
  # The word check (conductor#54), in the process, so the coverage counts it. The scenarios of
  # test/features/conductor-54.feature run it through scripts/check-retired-words.exs, as CI does.
  # The old words are built from two parts, so this file holds no retired word.
  use ExUnit.Case, async: true

  alias Conductor.RetiredWords

  @moduletag :tmp_dir

  @old "Check" <> "Step"
  @snake "check" <> "_step"
  @list "# The retired words.\n\n#{@old}, Check\n #{@snake} ,  check \n"
  @head "A retired word is back. Write the new word of priv/retired_words.txt in its place:"

  # A git work tree in `dir` with the list and `files`; a file whose text is :untracked stays out of git, but git does
  # not ignore it.
  defp check(dir, files) do
    {_, 0} = System.cmd("git", ["init", "-q", dir])

    for {path, text} <- Map.put_new(files, "priv/retired_words.txt", @list) do
      full = Path.join(dir, path)
      File.mkdir_p!(Path.dirname(full))
      File.write!(full, text)
    end

    RetiredWords.check(dir)
  end

  test "names the file, the line, the old word and the new word of each place, in the order of the list",
       %{tmp_dir: tmp} do
    files = %{
      "guides/a.md" => "# A\n\nEach #{@old} and each #{@snake} read Facts.\n",
      "lib/b.ex" => "alias Conductor.#{@old}s.CIGreen\nalias Lifecycle.#{@old}\n"
    }

    assert check(tmp, files) ==
             {1,
              [
                @head,
                "guides/a.md:3: #{@old} -> Check",
                "guides/a.md:3: #{@snake} -> check",
                "lib/b.ex:2: #{@old} -> Check"
              ]}
  end

  test "counts a word only when no letter or digit stands right before or after it", %{
    tmp_dir: tmp
  } do
    files = %{
      # Part of a longer CamelCase name, or a digit after it: no retired word.
      "lib/a.ex" => "Pre#{@old} #{@old}2 #{@old}er\n",
      # After an underscore or a dot, or before one: a whole word.
      "lib/b.ex" => "run_#{@snake}(x)\n#{@old}.check\n"
    }

    assert check(tmp, files) ==
             {1, [@head, "lib/b.ex:1: #{@snake} -> check", "lib/b.ex:2: #{@old} -> Check"]}
  end

  test "skips the decision log, the recorded answers, the list, the Story of conductor#54, the branch lists and the other paths",
       %{tmp_dir: tmp} do
    files = %{
      "docs/decisions/0003-x.md" => @old,
      "test/cassettes/a.json" => @old,
      "test/features/conductor-54.feature" => @old,
      # An approved list of the branch cleanup names real branches (conductor#390).
      "priv/branch_cleanup/conductor-1.txt" => @old,
      "scripts/a.exs" => @old,
      # A file that is no text holds no word.
      "priv/static/a.png" => <<0xFF, 0xFE>> <> @old,
      # A new file that git does not track, but does not ignore, counts.
      "config/new.exs" => "x = 1\n"
    }

    assert check(tmp, files) ==
             {0, ["no retired word in lib, guides, docs, priv, test, config, ROADMAP.md"]}
  end

  test "a tree with no list holds no retired word", %{tmp_dir: tmp} do
    {_, 0} = System.cmd("git", ["init", "-q", tmp])
    File.write!(Path.join(tmp, "ROADMAP.md"), @old)

    assert {0, _} = RetiredWords.check(tmp)
  end

  test "fails when git cannot list the files", %{tmp_dir: tmp} do
    # A .git file that points to no repo: git stops at it, and never reads a repo around the temp folder.
    File.write!(Path.join(tmp, ".git"), "gitdir: #{Path.join(tmp, "no-repo")}\n")
    assert {1, ["git ls-files failed: " <> why]} = RetiredWords.check(tmp)
    assert why =~ "not a git repository"
  end
end
