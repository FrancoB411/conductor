defmodule Conductor.Adapters.AISession.ClaudeCode.SessionSettingsTest do
  # conductor#506: an Engineer's allow rules name only the push of its own branch prefix, `engineer/<n>-`. The test
  # reads the patterns as Claude Code matches them: `*` matches any text.
  use ExUnit.Case, async: true

  import Conductor.Test.ClaudeCodePatterns, only: [covers?: 2]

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

  defp settings_file(dir), do: Path.join(dir, ".claude/settings.local.json")
  defp read(dir), do: dir |> settings_file() |> File.read!() |> Jason.decode!()
end
