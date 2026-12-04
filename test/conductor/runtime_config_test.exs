defmodule Conductor.RuntimeConfigTest do
  # config/runtime.exs reads the harness's token names and the Engineer folder from the env vars (conductor#31).
  # Not async: each test loads runtime.exs with process-wide env vars (test/support/start_command.ex).
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Engineer.ClaudeCode
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.StartCommand

  test "with no GITEA_ token set, the tokens are the harness's" do
    gitea =
      StartCommand.config(%{
        "harness_gitea_tech_lead_token" => "read-h",
        "harness_gitea_reviewer_token" => "merge-h"
      })[Gitea]

    assert gitea[:read_token] == "read-h"
    assert gitea[:merge_token] == "merge-h"
  end

  test "a GITEA_ token comes before the harness's" do
    gitea =
      StartCommand.config(%{
        "GITEA_TOKEN" => "read-g",
        "GITEA_REVIEWER_TOKEN" => "merge-g",
        "harness_gitea_tech_lead_token" => "read-h",
        "harness_gitea_reviewer_token" => "merge-h"
      })[Gitea]

    assert gitea[:read_token] == "read-g"
    assert gitea[:merge_token] == "merge-g"
  end

  test "with no token set, the tokens are nil" do
    gitea = StartCommand.config(%{})[Gitea]
    assert gitea[:read_token] == nil
    assert gitea[:merge_token] == nil
  end

  test "ENGINEER_FOLDER sets the Engineer folder, and the clone's repo stays" do
    engineer =
      StartCommand.config(%{"ENGINEER_FOLDER" => "/home/u/conductor-engineers"})[ClaudeCode]

    assert engineer[:folder] == "/home/u/conductor-engineers"
    assert engineer[:repo_base] == "ssh://git@dendral-git/dendral"
  end

  test "with no ENGINEER_FOLDER, the Engineer folder stays the one of config/config.exs" do
    assert StartCommand.config(%{})[ClaudeCode][:folder] == "/var/lib/conductor/engineers"
  end

  # A local `mix test` must not point the tests at the real Engineer folder of the shell (conductor#118).
  test "in the tests, ENGINEER_FOLDER changes neither the Engineer folder nor the token folder of config/test.exs" do
    with_folder =
      StartCommand.config(%{"ENGINEER_FOLDER" => "/home/u/conductor-engineers"}, :test)

    without = StartCommand.config(%{}, :test)

    assert with_folder[ClaudeCode][:folder] == without[ClaudeCode][:folder]
    assert with_folder[Conductor.Tokens][:folder] == Path.expand("_build/test/.tokens")
  end

  # The laws env is the test env with Lynx (config/laws.exs, ADR 0023), and an Engineer runs it locally too.
  test "in the laws env, ENGINEER_FOLDER changes neither the Engineer folder nor the token folder" do
    with_folder =
      StartCommand.config(%{"ENGINEER_FOLDER" => "/home/u/conductor-engineers"}, :laws)

    without = StartCommand.config(%{}, :laws)

    assert with_folder[ClaudeCode][:folder] == without[ClaudeCode][:folder]
    assert with_folder[Conductor.Tokens][:folder] == Path.expand("_build/test/.tokens")
  end
end
