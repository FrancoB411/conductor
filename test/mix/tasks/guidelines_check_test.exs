defmodule Mix.Tasks.Guidelines.CheckTest do
  # The CI entry point of the guideline check (app-template#13). async: false: it swaps the global Mix shell.
  use ExUnit.Case, async: false

  setup do
    Mix.shell(Mix.Shell.Process)
    on_exit(fn -> Mix.shell(Mix.Shell.IO) end)
  end

  test "the app template passes on its own copy" do
    Mix.Tasks.Guidelines.Check.run(["--app", "dendral/app-template"])

    assert_received {:mix_shell, :info,
                     [
                       "engineering-guidelines.md of dendral/app-template matches dendral/app-template's"
                     ]}
  end

  test "no app gives no verdict" do
    assert_raise Mix.Error, "guidelines.check needs --app <owner/repo>", fn ->
      Mix.Tasks.Guidelines.Check.run([])
    end
  end

  test "a failed check fails the task with its message" do
    assert_raise Mix.Error, ~r/no verdict for dendral\/app\z/, fn ->
      Mix.Tasks.Guidelines.Check.run(["--app", "dendral/app"])
    end
  end
end
