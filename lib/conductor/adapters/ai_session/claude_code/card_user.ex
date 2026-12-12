defmodule Conductor.Adapters.AISession.ClaudeCode.CardUser do
  @moduledoc """
  The Linux user of one Card, `card-<repo>-<n>` (guides/architecture/security-and-policy.md, section 3; conductor#107).
  The Engineer of the Card runs as this user, so the kernel keeps every other Engineer out of its home: its clone, its
  token, its Claude login and its state line.

  The root helper makes and removes the user: `session-user-root.sh create|delete card-<repo>-<n>`
  (`priv/adapters/shell/session-user-root.sh`; `scripts/setup-session-helper.sh` installs it once, with a sudo rule
  pinned by its sha256). `create/1` makes the user in the group `dendral-cards`, with a private home (0700), subuid and
  subgid ranges, and linger. `delete/1` ends the user's session, and removes the user and its home. Every other step
  runs as the Linux user of Conductor and acts as the Card's user with `sudo -n -u` (the sudo rule of the group
  `dendral-cards`), from the folder `/`, with the home of the Card's user and the PATH of Conductor after the user's own
  `~/.local/bin`. So the Engineer finds the same tools as Conductor, and none of Conductor's files. The Card's user
  writes each file of its home itself (`ClaudeCode.CardFiles`).

  The tests put a stand-in `sudo` first on the PATH (test/fixtures/shell/sudo), and run the root helper in its own test
  mode (`SESSION_USER_TEST=1`), so a test makes no Linux user.

  Config (`config :conductor, Conductor.Adapters.AISession.ClaudeCode`): `homes`, the folder of the homes (`/home`),
  `user_helper`, the root helper, and `user_env`, the PATH and the locale of Conductor and the ERL_FLAGS of the
  Engineer (config/runtime.exs).

  **Each Engineer's runtime takes its share of the workstation** (conductor#456; guides/architecture/capacity.md,
  "The Engineers and CI Share the Cores"). config/runtime.exs puts ERL_FLAGS of the config value
  `schedulers_per_runtime` (env `CONDUCTOR_ENGINEER_SCHEDULERS`, 4 when it is not set) into `user_env`. So each BEAM
  that the Engineer starts runs that many schedulers, not one for each thread of the machine, and no idle scheduler
  spins.
  No program runs in front of the Engineer's commands: the limit is one environment variable.

  **Bound:** one Linux user and one home for each Card whose Engineer runs, and for each Card whose clone holds work
  that is not pushed. A home holds the clone (about 250 MB with its `deps` and `_build`), the `claude` program (about
  200 MB) and a few MB more (`ClaudeCode.CardHome`). After 1,000 Card runs, with 10 running Engineers, the homes hold
  about 4.5 GB, and the homes that stayed for their work (guides/architecture/capacity.md).

  **Remover:** `delete/1`, at the Stop of the Engineer (`ClaudeCode.stop/1`). No remover deletes a home that stayed
  for its work: the warning asks a person to push it, or to stop the Engineer again once it is pushed.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.Config
  alias Conductor.Adapters.AISession.ClaudeCode.Programs
  alias Conductor.Scope

  # The root helper exits 3 when the user exists: another start made it, so this start goes on with it.
  @exists 3

  # The command of the Card's user that prints the file $1, and exits 66 when it is not there.
  @missing 66
  @read ~S(test -e "$1" || exit 66; exec cat -- "$1")

  # The Linux user of `card` (`<repo>#<n>`): `card-<repo>-<n>` in lowercase (`Conductor.Scope.engineer_name/1`).
  defp name(card), do: Scope.engineer_name(card)

  @doc """
  The name of the Linux user of `card` without its `card-`: `<repo>-<n>` in lowercase. It names the clone, the log, the
  model file and the token file of the Card.
  """
  @spec dash(String.t()) :: String.t()
  def dash(card) do
    "card-" <> dash = name(card)
    dash
  end

  @doc "The home of the Linux user of `card`: `<homes>/card-<repo>-<n>`."
  @spec home(String.t()) :: Path.t()
  def home(card), do: Path.join(Config.setting(:homes), name(card))

  @doc "Makes the Linux user of `card` with the root helper. A user that exists already is the user of this Card."
  @spec create(String.t()) :: :ok | {:error, term()}
  def create(card) do
    case Programs.run({:sudo, ["-n", Config.setting(:user_helper), "create", name(card)]}) do
      {:ok, _out} -> :ok
      {:error, {:sudo, @exists, _out}} -> :ok
      error -> error
    end
  end

  @doc """
  Removes the Linux user of `card` with the root helper: the helper ends its session, and removes the user and its
  home. A user that does not exist is removed already.
  """
  @spec delete(String.t()) :: :ok | {:error, term()}
  def delete(card) do
    case Programs.run({:sudo, ["-n", Config.setting(:user_helper), "delete", name(card)]}) do
      {:ok, _out} ->
        :ok

      {:error, {:sudo, _code, out}} = error ->
        if out =~ "#{name(card)} does not exist", do: :ok, else: error
    end
  end

  @doc "The command that the Linux user of `card` runs: `command` through `sudo -n -u`."
  @spec command(String.t(), {atom(), [String.t()]}) :: Programs.command()
  def command(card, command), do: {:as, sudo_args(card), command}

  @doc "Runs `command` as the Linux user of `card`: its output, or the error of its program."
  @spec run(String.t(), {atom(), [String.t()]}) ::
          {:ok, String.t()} | {:error, {atom(), non_neg_integer(), String.t()}}
  def run(card, command), do: Programs.run(command(card, command))

  @doc """
  The text of the file `path`, as the Linux user of `card` reads it; `{:error, :enoent}` when the user sees no such
  file.
  """
  @spec read(String.t(), Path.t()) :: {:ok, String.t()} | {:error, term()}
  def read(card, path) do
    case run(card, {:sh, ["-c", @read, "sh", path]}) do
      {:error, {:sh, @missing, _out}} -> {:error, :enoent}
      result -> result
    end
  end

  # `sudo -n -u <user> -- env HOME=<home> PATH=<path> ...`: the user's home, the PATH of Conductor after the user's own
  # bin, and the rest of `user_env`. sudo resets the environment.
  defp sudo_args(card) do
    home = home(card)
    {paths, others} = Enum.split_with(Config.setting(:user_env), &match?({"PATH", _path}, &1))
    path = Enum.join([Path.join(home, ".local/bin") | for({_name, path} <- paths, do: path)], ":")

    ["-n", "-u", name(card), "--", "env", "HOME=" <> home, "PATH=" <> path] ++
      for {name, value} <- others, do: "#{name}=#{value}"
  end
end
