defmodule Conductor.Adapters.AISession.ClaudeCode.WrapperTest do
  @moduledoc """
  The programs of the session wrapper (lib/conductor/adapters/ai_session/claude_code/wrapper.ex, conductor#117) refuses a
  PATH with no `sh` or no `elixir`, as the wrapper of each Engineer runs in them. The feature test of conductor#117 runs
  the wrapper itself.
  """

  # Not async: the test changes the PATH of the whole VM.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.AISession.ClaudeCode.Wrapper

  @moduletag :tmp_dir

  test "a PATH with no sh and no elixir gives an error that names them", %{tmp_dir: tmp} do
    path = System.get_env("PATH")
    empty = Path.join(tmp, "bin")
    File.mkdir_p!(empty)
    System.put_env("PATH", empty)
    on_exit(fn -> System.put_env("PATH", path) end)

    assert {:error, reason} = Wrapper.programs(Path.join(tmp, "session_end.exs"))
    assert reason =~ "no sh or no elixir on the PATH"
  end
end
