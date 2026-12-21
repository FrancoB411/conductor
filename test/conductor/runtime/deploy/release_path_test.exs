defmodule Conductor.Runtime.Deploy.ReleasePathTest do
  # dendral/conductor#686: one command name runs one program. Erlang's launcher puts `<root>/erts-<v>/bin:<root>/bin`
  # before the PATH of the BEAM, and the `bin/` of Conductor's release holds the release's own `conductor`. The PATH
  # that Conductor gives each session (the TechLead's tmux session, and each Engineer's `user_env`) has no such
  # folder, so `conductor` names the command of scripts/conductor.
  use ExUnit.Case, async: true

  alias Conductor.Runtime.Deploy.ReleasePath

  @moduletag :tmp_dir

  # A release root with its own `bin/conductor` and an erts folder, and a stand-in of /usr/local/bin/conductor.
  defp folders(tmp) do
    root = Path.join(tmp, "_build/prod/rel/conductor")
    local = Path.join(tmp, "usr/local/bin")
    File.mkdir_p!(Path.join(root, "erts-15.2/bin"))

    for {dir, text} <- [
          {Path.join(root, "bin"), "echo 'Usage: conductor COMMAND [ARGS]'"},
          {local, "echo 'the command of scripts/conductor'"}
        ] do
      File.mkdir_p!(dir)
      File.write!(Path.join(dir, "conductor"), "#!/bin/sh\n#{text}\n")
      File.chmod!(Path.join(dir, "conductor"), 0o755)
    end

    {root, local}
  end

  defp command_v(path) do
    {out, 0} = System.cmd("/bin/sh", ["-c", "command -v conductor"], env: [{"PATH", path}])
    String.trim(out)
  end

  test "the PATH of a session finds /usr/local/bin/conductor, never the release's bin/conductor",
       %{tmp_dir: tmp} do
    {root, local} = folders(tmp)
    # The PATH that Erlang's launcher gives the BEAM of the release.
    beam =
      Enum.join(
        [Path.join(root, "erts-15.2/bin"), Path.join(root, "bin"), local, "/usr/bin", "/bin"],
        ":"
      )

    assert command_v(beam) == Path.join(root, "bin/conductor")

    session = ReleasePath.without_bin(beam, root)

    assert command_v(session) == Path.join(local, "conductor")
    # The BEAM keeps its erts folder: it finds its own helper programs there.
    assert session ==
             Enum.join([Path.join(root, "erts-15.2/bin"), local, "/usr/bin", "/bin"], ":")
  end

  test "a release root with a trailing slash, or a folder named twice, leaves no release bin/" do
    path = "/rel/bin:/usr/local/bin:/rel/bin/:/usr/bin"
    assert ReleasePath.without_bin(path, "/rel/") == "/usr/local/bin:/usr/bin"
  end

  test "a PATH with no release folder stays as it is" do
    assert ReleasePath.without_bin("/usr/local/bin:/usr/bin:/bin", "/rel") ==
             "/usr/local/bin:/usr/bin:/bin"

    assert ReleasePath.without_bin("/release/bin:/usr/bin", "/rel") == "/release/bin:/usr/bin"
  end
end
