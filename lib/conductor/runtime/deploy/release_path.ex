defmodule Conductor.Runtime.Deploy.ReleasePath do
  @moduledoc """
  The PATH of a copy of Conductor without the `bin/` of its release (conductor#686). Erlang's launcher puts
  `<root>/erts-<v>/bin:<root>/bin` before the PATH of the BEAM. The release's `bin/` holds the release's own program
  `conductor`, which knows no `attach`. Each session that Conductor starts (the TechLead's tmux session, and each
  Engineer through `user_env`) gets the PATH of the BEAM. So `config/runtime.exs` takes the release's `bin/` out at
  boot, and `conductor` names the command of `scripts/conductor`, `/usr/local/bin/conductor`, in every session.

  The erts folder stays: the BEAM finds its own helper programs there. Conductor runs the release's programs by their
  full paths (the Deploy config), never through the PATH.
  """

  @doc "The PATH `path` without the folder `bin/` of the release root `root`."
  @spec without_bin(String.t(), Path.t()) :: String.t()
  def without_bin(path, root) do
    bin = Path.join(Path.expand(root), "bin")

    path
    |> String.split(":")
    |> Enum.reject(&(&1 != "" and Path.expand(&1) == bin))
    |> Enum.join(":")
  end
end
