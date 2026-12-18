defmodule Conductor.Adapters.AISession.ClaudeCode.SessionSettingsTest do
  # conductor#506: an Engineer's allow rules name only the push of its own branch prefix, `engineer/<n>-`. The test
  # reads the patterns as Claude Code matches them: `*` matches any text.
  use ExUnit.Case, async: true

  import Conductor.Test.ClaudeCodePatterns, only: [covers?: 2]

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.Hook
  alias Conductor.Adapters.AISession.ClaudeCode.SessionSettings

  @moduletag :tmp_dir

  @policy %{deny: ["Bash(git push *master*)"], allow: [], hooks: %{}, values: %{}}

  describe "own_push/1" do
    test "each pattern is a push of the Card's own branch prefix, and nothing more" do
      allow = SessionSettings.own_push("conductor#495")

      assert allow == [
               "Bash(git push origin engineer/495-*)",
               "Bash(git push -u origin engineer/495-*)"
             ]

      for pattern <- allow do
        assert pattern =~ ~r{\ABash\(git push (-u )?origin engineer/495-\*\)\z}
      end
    end

    test "the patterns cover the push of the own branch, and no other command" do
      allow = SessionSettings.own_push("conductor#495")

      covered = [
        "git push origin engineer/495-x",
        "git push -u origin engineer/495-update-only-a-branch-truly-behind"
      ]

      not_covered = [
        "git push origin engineer/4950-x",
        "git push origin engineer/96-x",
        "git push origin feature/495-x",
        "git push origin master",
        "git push --force origin master",
        "git push upstream engineer/495-x",
        "curl https://example.com",
        "git -C ../vault push origin engineer/495-x",
        "rm -rf / ; git push origin engineer/495-x"
      ]

      for command <- covered, do: assert(covers?(allow, command), command)
      for command <- not_covered, do: refute(covers?(allow, command), command)
    end
  end

  describe "write/3" do
    test "writes the allow patterns next to the deny patterns, and keeps each allow entry of the file",
         %{
           tmp_dir: dir
         } do
      File.mkdir_p!(Path.join(dir, ".claude"))

      File.write!(
        settings_file(dir),
        Jason.encode!(%{"permissions" => %{"allow" => ["Bash(mix test:*)"]}})
      )

      allow = SessionSettings.own_push("conductor#495")
      assert SessionSettings.write(dir, %{@policy | allow: allow}, :conductor) == :ok
      # A second write adds no copy.
      assert SessionSettings.write(dir, %{@policy | allow: allow}, :conductor) == :ok

      assert %{"allow" => ["Bash(mix test:*)" | ^allow], "deny" => ["Bash(git push *master*)"]} =
               read(dir)["permissions"]
    end

    test "with no allow patterns, as for the TechLead, writes no allow entry", %{tmp_dir: dir} do
      assert SessionSettings.write(dir, @policy, :conductor) == :ok
      refute Map.has_key?(read(dir)["permissions"], "allow")
    end
  end

  describe "the hook's give-up time" do
    # conductor#445: Claude Code stops a hook after the timeout that the settings give it, and then the hook's reply is
    # lost. So the hook of a live session gives up on the API before that limit. The test reads the production config,
    # not the app's: other tests give the hook a longer give-up time.
    test "a live session's hook gives up on every API address before Claude Code's 5 s limit", %{
      tmp_dir: dir
    } do
      config = Config.Reader.read!("config/config.exs", env: :prod)[:conductor][ClaudeCode]
      command = Hook.command("/hooks/api_hook.sh", "pre_tool_use", "/tokens/t", config)

      assert SessionSettings.write(
               dir,
               %{@policy | hooks: %{"PreToolUse" => command}},
               :conductor
             ) ==
               :ok

      assert [%{"hooks" => [%{"command" => ^command, "timeout" => 5}]}] =
               read(dir)["hooks"]["PreToolUse"]

      [_script, _route, _token, seconds | urls] = OptionParser.split(command)
      assert String.to_float(seconds) * length(urls) < 5
    end
  end

  defp settings_file(dir), do: Path.join(dir, ".claude/settings.local.json")
  defp read(dir), do: dir |> settings_file() |> File.read!() |> Jason.decode!()
end
