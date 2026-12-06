defmodule Conductor.SetupSessionHelperTest do
  @moduledoc """
  The one-time root setup of the Card users (scripts/setup-session-helper.sh, conductor#107) installs Conductor's copy
  of the root helper and a sudo rule that pins that copy by its sha256. The test runs the script in its test mode, which
  needs no root and writes under a temporary folder.
  """

  use ExUnit.Case, async: true

  @moduletag :tmp_dir

  test "on installs the helper and pins it by its sha256 in the sudo rule; off removes both", %{
    tmp_dir: tmp
  } do
    env = [{"SETUP_HELPER_TEST", "1"}, {"SETUP_HELPER_ROOT", tmp}]
    helper = Path.join(tmp, "opt/dendral-session-helper/session-user-root.sh")
    rule = Path.join(tmp, "etc/sudoers.d/conductor-card-users")

    assert {_out, 0} =
             System.cmd(Path.expand("scripts/setup-session-helper.sh"), ["on", "conductor"],
               env: env
             )

    assert File.read!(helper) == File.read!("priv/adapters/shell/session-user-root.sh")
    sha = :sha256 |> :crypto.hash(File.read!(helper)) |> Base.encode16(case: :lower)

    assert File.read!(rule) =~ "\nconductor ALL=(root) NOPASSWD: sha256:#{sha} #{helper} *\n"
    assert File.read!(rule) =~ "\nconductor ALL=(%dendral-cards) NOPASSWD: ALL\n"
    assert File.stat!(rule).mode |> Bitwise.band(0o777) == 0o440

    assert {_out, 0} =
             System.cmd(Path.expand("scripts/setup-session-helper.sh"), ["off"], env: env)

    refute File.exists?(rule)
    refute File.exists?(helper)
  end

  test "on refuses a name that is not a Linux user name, and changes nothing", %{tmp_dir: tmp} do
    env = [{"SETUP_HELPER_TEST", "1"}, {"SETUP_HELPER_ROOT", tmp}]

    assert {out, 1} =
             System.cmd(Path.expand("scripts/setup-session-helper.sh"), ["on", "a b"],
               env: env,
               stderr_to_stdout: true
             )

    assert out =~ "is not a Linux user name"
    assert File.ls!(tmp) == []
  end
end
