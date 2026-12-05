defmodule Conductor.ShellScriptsTest do
  @moduledoc """
  The check of the allowed list of shell scripts (test/support/shell_scripts.ex, conductor#227), on a git work tree in
  a temporary folder.
  """
  use ExUnit.Case, async: true

  alias Conductor.ShellScripts

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} do
    {_out, 0} = System.cmd("git", ["init", "--quiet", tmp])
    :ok
  end

  test "a file with the shebang of a shell is a script, whatever its name", %{tmp_dir: tmp} do
    ShellScripts.write!(tmp, "bin/plain", "#!/bin/sh\n")
    ShellScripts.write!(tmp, "bin/by-env", "#!/usr/bin/env -S bash -e\n")
    ShellScripts.write!(tmp, "bin/zsh", "#!/usr/bin/zsh\n")
    ShellScripts.write!(tmp, "bin/elixir", "#!/usr/bin/env elixir\n")
    ShellScripts.write!(tmp, "bin/empty", "")
    ShellScripts.write!(tmp, "bin/bare", "#!\n")
    ShellScripts.write!(tmp, "lib/a.ex", "defmodule A, do: nil\n")
    ShellScripts.write!(tmp, "notes.sh", "no shebang\n")

    assert ShellScripts.scripts(tmp) == ["bin/by-env", "bin/plain", "bin/zsh", "notes.sh"]
  end

  test "a file that git ignores is no script of the tree", %{tmp_dir: tmp} do
    ShellScripts.write!(tmp, ".gitignore", "/tmp/\n")
    ShellScripts.write!(tmp, "tmp/scratch.sh", "echo scratch\n")
    assert ShellScripts.scripts(tmp) == []
    assert ShellScripts.check(tmp) == :ok
  end

  test "a listed line with no reason fails, and names the line", %{tmp_dir: tmp} do
    ShellScripts.write!(tmp, "scripts/a.sh", "echo a\n")
    ShellScripts.write!(tmp, ShellScripts.list(), "# a comment\n\nscripts/a.sh\n")

    assert {:error, message} = ShellScripts.check(tmp)
    assert message =~ "scripts/a.sh has no reason"
    refute message =~ "not on"
  end

  test "a listed file that is not in the tree fails, so the list stays true", %{tmp_dir: tmp} do
    ShellScripts.write!(tmp, ShellScripts.list(), "scripts/gone.sh  # it was here\n")

    assert {:error, message} = ShellScripts.check(tmp)
    assert message =~ "scripts/gone.sh is not a shell script of the tree"
  end

  test "an unlisted shebang file with no .sh name fails, and names the file", %{tmp_dir: tmp} do
    ShellScripts.write!(tmp, "bin/step", "#!/usr/bin/env bash\necho step\n")
    ShellScripts.write!(tmp, ShellScripts.list(), "# no line\n")

    assert {:error, message} = ShellScripts.check(tmp)
    assert message =~ "bin/step: a shell script that is not on config/shell-scripts.allowed"
  end

  test "a tree that holds only listed scripts passes", %{tmp_dir: tmp} do
    ShellScripts.write!(tmp, "scripts/start.sh", "echo start\n")
    ShellScripts.write!(tmp, "bin/hook", "#!/bin/sh\n")
    ShellScripts.write!(tmp, "bin/tool", "#!/usr/bin/env elixir\n")

    ShellScripts.write!(
      tmp,
      ShellScripts.list(),
      "scripts/start.sh  # the bootstrap\nbin/hook  # a hook that starts in milliseconds\n"
    )

    assert ShellScripts.check(tmp) == :ok
  end

  test "rotate-log.sh is on the list of this clone with the Owner's reason and its shortcut tag" do
    reason = ShellScripts.listed(File.cwd!())["priv/adapters/shell/rotate-log.sh"]
    assert reason =~ "the Owner's reason"
    assert reason =~ "conductor#215"

    {:ok, text} = File.read(ShellScripts.list())
    assert text =~ "# shortcut: [sc-2e9fbbc9]"
    assert File.read!("priv/adapters/shell/rotate-log.sh") =~ "# shortcut: [sc-2e9fbbc9]"
  end

  test "a tree with no list fails on each script", %{tmp_dir: tmp} do
    ShellScripts.write!(tmp, "run.sh", "echo run\n")
    assert {:error, message} = ShellScripts.check(tmp)
    assert message =~ "run.sh: a shell script that is not on config/shell-scripts.allowed"
  end

  test "every line of the list of this clone has a reason" do
    {:ok, text} = File.read(ShellScripts.list())

    entries =
      for line <- String.split(text, "\n"),
          line != "",
          not String.starts_with?(line, "#"),
          do: line

    assert map_size(ShellScripts.listed(File.cwd!())) == length(entries)
  end
end
