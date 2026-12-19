defmodule Conductor.Architecture.MarkdownLinksPublicGiteaTest do
  # dendral/guides communication-style-guide.md, "Link Each Thing You Name" (conductor#557): write each link in the
  # form that the Owner opens. A Dendral Gitea link starts with https://git.dendral.net/. The test fails on each line
  # of a tracked Markdown file that links Gitea at an address that opens only on the workstation, and names the file
  # and the line.
  use ExUnit.Case, async: true

  @local_gitea ~r/(127\.0\.0\.1|localhost|gitea):3000\//

  test "no tracked Markdown file links Gitea at a local address" do
    {files, 0} = System.cmd("git", ["ls-files", "*.md"])
    assert local_links(String.split(files, "\n", trim: true)) == []
  end

  @tag :tmp_dir
  test "a Markdown file with a local Gitea link is named with its line", %{tmp_dir: dir} do
    file = Path.join(dir, "guide.md")

    File.write!(file, """
    See [the guides](https://git.dendral.net/dendral/guides/src/branch/master/README.md).
    See [card 1](http://127.0.0.1:3000/dendral/conductor/issues/1).
    """)

    assert local_links([file]) == [
             "#{file}:2 links Gitea at a local address: See [card 1](http://127.0.0.1:3000/dendral/conductor/issues/1)."
           ]
  end

  defp local_links(files) do
    for file <- files,
        {line, number} <- file |> File.read!() |> String.split("\n") |> Enum.with_index(1),
        Regex.match?(@local_gitea, line),
        do: "#{file}:#{number} links Gitea at a local address: #{line}"
  end
end
