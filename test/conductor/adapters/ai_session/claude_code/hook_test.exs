defmodule Conductor.Adapters.AISession.ClaudeCode.HookTest do
  # conductor#311: `Hook.conductor_server/1` names the path of the MCP config that it cannot write, so the TechLead's
  # start fails with the reason.
  use ExUnit.Case, async: true

  alias Conductor.Adapters.AISession.ClaudeCode.Hook

  @moduletag :tmp_dir

  test "a folder that is a file gives the path of the config and the reason", %{tmp_dir: tmp} do
    folder = Path.join(tmp, "a-file")
    File.write!(folder, "")

    assert {:error, {path, :enotdir}} =
             Hook.conductor_server(folder: folder, api_urls: ["http://127.0.0.1:4000"])

    assert String.starts_with?(path, Path.join(folder, ".hooks"))
  end
end
