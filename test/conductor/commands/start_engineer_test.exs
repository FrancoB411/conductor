defmodule Conductor.Commands.StartEngineerTest do
  @moduledoc "StartEngineer starts the configured Engineer command once for each Card (lib/conductor/commands/start_engineer.ex)."

  # Not async: the test GitHost and the test Shell are named processes, and one test changes the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Commands.StartEngineer
  alias Conductor.FakeGitHost
  alias Conductor.FakeShell
  alias Conductor.Scope

  @config Application.compile_env(:conductor, StartEngineer)

  setup do
    start_supervised!(FakeGitHost)
    start_supervised!(FakeShell)
    FakeGitHost.add_card("conductor#7")
    on_exit(fn -> Application.put_env(:conductor, StartEngineer, @config) end)
    :ok
  end

  test "starts the Engineer command of the config in the Card's clone, then adds the Building label" do
    Application.put_env(
      :conductor,
      StartEngineer,
      Keyword.put(@config, :command, "any-engineer --go")
    )

    assert StartEngineer.run(Scope.system(), %{card: "conductor#7"}) == :ok

    assert FakeShell.clones() == [
             {"ssh://git@dendral-git/dendral/conductor.git", "/engineers/conductor-7"}
           ]

    assert FakeShell.sessions() == %{
             "card-conductor-7" => {"/engineers/conductor-7", "any-engineer --go"}
           }

    assert FakeGitHost.labels("conductor#7") == ["Building"]
  end

  test "starts nothing when the Card's session runs, and still adds the label" do
    FakeShell.start_session("card-conductor-7", "/elsewhere", "running")

    assert StartEngineer.run(Scope.system(), %{card: "conductor#7"}) == :ok

    assert FakeShell.clones() == []
    assert FakeShell.sessions() == %{"card-conductor-7" => {"/elsewhere", "running"}}
    assert FakeGitHost.labels("conductor#7") == ["Building"]
  end

  test "with no Engineer command in config, it clones nothing and starts nothing" do
    Application.put_env(:conductor, StartEngineer, Keyword.delete(@config, :command))

    assert StartEngineer.run(Scope.system(), %{card: "conductor#7"}) ==
             {:error, :no_engineer_command}

    assert FakeShell.clones() == []
    assert FakeGitHost.labels("conductor#7") == []
  end

  test "an Engineer's Scope may not start an Engineer" do
    engineer = Scope.for_account("engineer-1", :engineer)
    assert StartEngineer.run(engineer, %{card: "conductor#7"}) == {:error, :unauthorized}
    assert FakeShell.sessions() == %{}
  end

  test "no file of the Commands names an AI tool, so any Engineer command runs" do
    for file <- Path.wildcard("lib/conductor/commands/**/*.ex") do
      refute File.read!(file) =~ ~r/claude|anthropic|codex|openai|gemini|copilot|aider|cursor/i,
             file
    end
  end
end
