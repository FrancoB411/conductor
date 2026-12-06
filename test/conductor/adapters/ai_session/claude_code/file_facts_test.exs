defmodule Conductor.Adapters.AISession.ClaudeCode.FileFactsTest do
  # conductor#126: the file facts of a path that an Engineer's tool call names: inside the Card's clone, with each link
  # followed, and ignored by git there. Unit level on a real git repo in a temporary folder, as the Linux user of
  # Conductor; file_facts_card_user_test.exs runs them as a Card user.
  use ExUnit.Case, async: true

  alias Conductor.Adapters.AISession.ClaudeCode.FileFacts

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} do
    clone = Path.join(tmp, "conductor-126")
    {_out, 0} = System.cmd("git", ["init", "--quiet", clone])
    File.write!(Path.join(clone, ".gitignore"), ".envrc\ndeps/\n")
    File.write!(Path.join(clone, ".envrc"), "export SECRET=x\n")
    File.mkdir_p!(Path.join(clone, "lib"))
    File.write!(Path.join(clone, "lib/tracked.ex"), "")
    # A tracked file that a pattern of .gitignore matches: git ignores no tracked file.
    File.mkdir_p!(Path.join(clone, "deps"))
    File.write!(Path.join(clone, "deps/kept.exs"), "")

    {_out, 0} =
      System.cmd("git", [
        "-C",
        clone,
        "add",
        "-f",
        "lib/tracked.ex",
        "deps/kept.exs",
        ".gitignore"
      ])

    {:ok, clone: clone, tmp: tmp}
  end

  test "a git-ignored file is inside and ignored, by its absolute or its relative path", %{
    clone: clone
  } do
    for path <- [".envrc", Path.join(clone, ".envrc"), "deps/new.exs"] do
      assert %{inside: true, ignored: true} = FileFacts.of(clone, path, :conductor), path
    end
  end

  test "a tracked file and a new file that git does not ignore are inside and not ignored", %{
    clone: clone
  } do
    assert FileFacts.of(clone, "lib/tracked.ex", :conductor) == %{
             inside: true,
             ignored: false,
             relative: "lib/tracked.ex"
           }

    assert FileFacts.of(clone, "lib/x.ex", :conductor) == %{
             inside: true,
             ignored: false,
             relative: "lib/x.ex"
           }

    assert FileFacts.of(clone, "new/folder/x.ex", :conductor).relative == "new/folder/x.ex"
    assert %{ignored: false} = FileFacts.of(clone, "deps/kept.exs", :conductor)
  end

  test "a path outside the clone is outside, also through .. or a clone with a longer name", %{
    clone: clone,
    tmp: tmp
  } do
    for path <- ["../other/x.ex", Path.join(tmp, "conductor-1260/x.ex"), "/etc/passwd"] do
      assert FileFacts.of(clone, path, :conductor) == %{
               inside: false,
               ignored: false,
               relative: nil
             },
             path
    end
  end

  test "a link in the clone that points out of it is outside; one that points in is inside", %{
    clone: clone,
    tmp: tmp
  } do
    outside = Path.join(tmp, "outside")
    File.mkdir_p!(outside)
    File.ln_s!(outside, Path.join(clone, "out"))
    File.ln_s!(Path.join(clone, "lib"), Path.join(clone, "in"))

    assert %{inside: false} = FileFacts.of(clone, "out/x.ex", :conductor)

    assert %{inside: true, relative: "lib/tracked.ex"} =
             FileFacts.of(clone, "in/tracked.ex", :conductor)
  end

  test "a clone reached through a link resolves as the clone", %{clone: clone, tmp: tmp} do
    link = Path.join(tmp, "via-link")
    File.ln_s!(clone, link)

    assert %{inside: true, ignored: true} =
             FileFacts.of(link, Path.join(link, ".envrc"), :conductor)

    assert %{inside: true} = FileFacts.of(clone, Path.join(link, "lib/x.ex"), :conductor)
  end

  # A clone folder that is gone: git cannot even enter it. A plain folder under the test's tmp_dir does not serve, since
  # tmp_dir sits inside the project's own git repo, where git finds that repo and answers for it.
  test "a clone that git cannot read counts each path in it as ignored, the safe side", %{
    tmp: tmp
  } do
    gone = Path.join(tmp, "gone")
    assert %{inside: true, ignored: true} = FileFacts.of(gone, "lib/x.ex", :conductor)
  end

  test "a loop of links ends, and the path counts as outside the clone", %{clone: clone, tmp: tmp} do
    File.ln_s!(Path.join(tmp, "b"), Path.join(tmp, "a"))
    File.ln_s!(Path.join(tmp, "a"), Path.join(tmp, "b"))
    assert %{inside: false} = FileFacts.of(clone, Path.join(tmp, "a/x"), :conductor)
  end
end
