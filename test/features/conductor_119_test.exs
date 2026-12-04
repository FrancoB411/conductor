defmodule Conductor.Features.Conductor119Test do
  # dendral/conductor#119: CI fails a shortcut tag with no sc- ID or no upgrade Card. The steps run the real script of
  # CI (scripts/check-shortcut-tags.sh) on a git repo in a temp folder, and on this repo for scenario 4.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # A tag in this file would be a tag of this repo, so the texts build "shortcut:" from two parts.
  use Cabbage.Feature, async: true, file: "conductor-119.feature"

  @moduletag :tmp_dir

  @mark "short" <> "cut:"
  @script Path.expand("scripts/check-shortcut-tags.sh")

  # Scenario: CI fails a tag with no ID
  # Scenario: CI fails a tag with no upgrade Card

  defgiven ~r/^a commit that adds "(?<line>[^"]+)"\z/, %{line: line}, %{tmp_dir: tmp} do
    commit(tmp, %{"lib/a.ex" => "x = 1\n" <> line <> "\n"})
    {:ok, %{dir: tmp}}
  end

  # Scenario: CI passes a full tag

  defgiven ~r/^a commit whose tags each have an sc- ID and "the upgrade path is <repo>#<n>"\z/,
           _,
           %{tmp_dir: tmp} do
    commit(tmp, %{
      "lib/a.ex" => "# #{@mark} [sc-0123abcd] one page; the upgrade path is conductor#1\nx = 1\n",
      # A tag of two lines, in a doc: its Card is on the second line.
      "docs/b.md" =>
        "Text.\n\n#{@mark} [sc-89abcdef] no cache; the upgrade path is\nDendral-Platform#742\n",
      # A file that git does not track is no part of the commit.
      "untracked.ex" => :untracked
    })

    {:ok, %{dir: tmp}}
  end

  defwhen ~r/^CI runs the shortcut format check\z/, _, %{dir: dir} do
    {:ok, %{result: System.cmd(@script, [dir], stderr_to_stdout: true)}}
  end

  defthen ~r/^the check fails and names the file, the line and the missing ID\z/, _, %{
    result: {out, code}
  } do
    assert code == 1
    assert out =~ "lib/a.ex:2: the shortcut tag has no id [sc-xxxxxxxx] after shortcut:"
    refute out =~ "names no upgrade Card"
  end

  defthen ~r/^the check fails and names the file, the line and the missing Card\z/, _, %{
    result: {out, code}
  } do
    assert code == 1

    assert out =~
             "lib/a.ex:2: the shortcut tag names no upgrade Card (the upgrade path is <repo>#<n>)"

    refute out =~ "has no id"
  end

  defthen ~r/^the check passes\z/, _, %{result: {out, code}} do
    assert {code, out} ==
             {0,
              "every shortcut tag has its id and its upgrade Card: Dendral-Platform#742, conductor#1\n"}
  end

  # Scenario: Every tag on master passes

  defgiven ~r/^master after this Card merges\z/, _, _ do
    {:ok, %{dir: File.cwd!()}}
  end

  defwhen ~r/^the Engineer runs the shortcut format check on master\z/, _, %{dir: dir} do
    {:ok, %{result: System.cmd(@script, [dir], stderr_to_stdout: true)}}
  end

  defthen ~r/^the check passes, and each Card that a tag names exists on Gitea\z/, _, %{
    result: {out, code}
  } do
    assert code == 0

    assert ["every shortcut tag has its id and its upgrade Card: " <> named] =
             String.split(out, "\n", trim: true)

    cards = String.split(named, ", ")

    # The Engineer checks on Gitea that each of these Cards is open (the comment at the top of the feature file).
    assert "conductor#94" in cards
    assert Enum.all?(cards, &Regex.match?(~r/\A(conductor|Dendral-Platform)#\d+\z/, &1)), named
  end

  # A git repo in `dir` that tracks each file of `files`, but a file whose text is :untracked.
  defp commit(dir, files) do
    {_, 0} = System.cmd("git", ["init", "-q", dir])

    for {path, text} <- files do
      full = Path.join(dir, path)
      File.mkdir_p!(Path.dirname(full))

      case text do
        :untracked ->
          File.write!(full, "# #{@mark} no id\n")

        text ->
          File.write!(full, text)
          {_, 0} = System.cmd("git", ["add", path], cd: dir)
      end
    end
  end
end
