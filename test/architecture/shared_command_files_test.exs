defmodule Conductor.Architecture.SharedCommandFilesTest do
  @moduledoc """
  A new Command is one new file: the shared Command files name no single Command (conductor#249;
  guides/architecture/modules.md, section 3). The failure names the file and the Command.
  """

  use ExUnit.Case, async: true

  alias Conductor.SharedCommandFiles

  test "no shared Command file names a single Command" do
    assert length(SharedCommandFiles.names()) >= 13
    assert SharedCommandFiles.check() == :ok
  end

  test "a shared file that names a Command by its name or its module fails" do
    files = [
      {"lib/a.ex", "@names [:move_card]"},
      {"lib/b.ex", "alias Conductor.Commands.MoveCard"},
      {"lib/c.ex", "def all, do: @command_names"}
    ]

    assert {:error, message} = SharedCommandFiles.check(files, ["move_card"])
    assert message =~ "lib/a.ex: move_card"
    assert message =~ "lib/b.ex: MoveCard"
    refute message =~ "lib/c.ex"
  end
end
