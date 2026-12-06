defmodule Conductor.Adapters.AISession.ClaudeCode.ModelFileTest do
  @moduledoc """
  The model file of a Card (lib/conductor/adapters/ai_session/claude_code/settings.ex, conductor#212): a write or a
  delete that fails gives an error that names the file, so a restart or a stop does not report success in silence.
  The restart tests of claude_code_test.exs prove the file on a real path.
  """

  use ExUnit.Case, async: true

  alias Conductor.Adapters.AISession.ClaudeCode.Settings

  @moduletag :tmp_dir

  test "a model file whose folder is a file is not written, and the error names the file", %{
    tmp_dir: tmp
  } do
    File.write!(Path.join(tmp, "engineers"), "a file, not a folder")
    path = Path.join([tmp, "engineers", "conductor-7.model"])

    assert {:error, {^path, _reason}} = Settings.write_model(path, "sonnet")
  end

  test "a model file that is a folder with content is not deleted, and the error names the file",
       %{tmp_dir: tmp} do
    path = Path.join(tmp, "conductor-7.model")
    File.mkdir_p!(Path.join(path, "inside"))

    assert {:error, {^path, _reason}} = Settings.forget_model(path)
  end
end
