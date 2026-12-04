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

  # conductor#188: a copy runs as a release of MIX_ENV=prod, and its config comes from the env vars of the start and
  # the Deploy.
  describe "the prod config of a copy" do
    @copy %{
      "CONDUCTOR_COPY" => "blue",
      "DATABASE_PATH" => "/home/u/conductor/conductor.db",
      "SECRET_KEY_BASE" => "a-secret-key-value",
      "PORT" => "4011",
      "ENGINEER_FOLDER" => "/home/u/conductor-engineers",
      "GITEA_TOKEN" => "read-value"
    }

    test "with every setting, it serves on the loopback over HTTP, from the folders and database of the env" do
      config = StartCommand.config(@copy, :prod)
      endpoint = config[ConductorWeb.Endpoint]

      assert endpoint[:http][:ip] == {127, 0, 0, 1}
      assert endpoint[:http][:port] == 4011
      assert endpoint[:url] == [host: "localhost", port: 4011, scheme: "http"]
      assert endpoint[:check_origin] == ["//localhost", "//127.0.0.1"]
      assert endpoint[:secret_key_base] == "a-secret-key-value"
      assert config[Conductor.Runtime.Storage.Repo][:database] == "/home/u/conductor/conductor.db"
      assert config[ClaudeCode][:folder] == "/home/u/conductor-engineers"
      assert config[Conductor.Tokens][:folder] == "/home/u/conductor-engineers/.tokens"
      assert config[Gitea][:read_token] == "read-value"
    end

    test "the harness's read token is enough" do
      env =
        @copy |> Map.delete("GITEA_TOKEN") |> Map.put("harness_gitea_tech_lead_token", "read-h")

      assert StartCommand.config(env, :prod)[Gitea][:read_token] == "read-h"
    end

    test "a missing setting stops the start, and the error names it and no value" do
      for name <- ~w(DATABASE_PATH SECRET_KEY_BASE PORT ENGINEER_FOLDER GITEA_TOKEN) do
        # An empty PORT fails earlier, in the port line of every env.
        empty = if name == "PORT", do: [], else: [Map.put(@copy, name, "")]

        for missing <- [Map.delete(@copy, name) | empty] do
          error = assert_raise RuntimeError, fn -> StartCommand.config(missing, :prod) end
          assert error.message =~ "environment variable #{name} is missing"
          refute error.message =~ "a-secret-key-value"
          refute error.message =~ "read-value"
        end
      end
    end

    test "a release that is no copy needs no port, Engineer folder or token, and keeps the https URL" do
      env = Map.take(@copy, ~w(DATABASE_PATH SECRET_KEY_BASE))
      endpoint = StartCommand.config(env, :prod)[ConductorWeb.Endpoint]
      assert endpoint[:url] == [host: "example.com", port: 443, scheme: "https"]
      assert endpoint[:http][:ip] == {0, 0, 0, 0, 0, 0, 0, 0}
    end
  end
end
