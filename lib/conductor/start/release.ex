defmodule Conductor.Start.Release do
  @moduledoc """
  The release of the start command (conductor#188): the start builds, migrates and starts Blue as a release of
  `MIX_ENV=prod`, with the same `build`, `migrate` and `server` of the Deploy config (`config :conductor,
  Conductor.Runtime.Deploy`) as a Deploy runs.

  The release needs SECRET_KEY_BASE. With none in the env, the start reads it from `~/conductor/secret-key-base`, and
  makes that file, mode 600, on the first start. A Deploy hands it on in the env, so a cookie signed before a Deploy
  works after it.

  **Bound:** one file, `~/conductor/secret-key-base`, of one line, after any number of starts
  (guides/architecture/capacity.md).

  **Remover:** none needed: the start writes the file only when none exists.
  """

  @doc "The `server` command of the Deploy config: the start of the release."
  @spec server() :: [String.t()]
  def server, do: deploy(:server)

  @doc """
  Builds the release in the run copy `run`, with `env` on top of this env: `:ok`, or `{:error, reason}` that names the
  step that failed. The output goes to the terminal of `make start`.
  """
  @spec build(Path.t(), [{String.t(), String.t()}]) :: :ok | {:error, String.t()}
  def build(run, env), do: steps(deploy(:build), run, env)

  @doc "Migrates the one database with the release of the run copy `run`, as `build/2` runs a step."
  @spec migrate(Path.t(), [{String.t(), String.t()}]) :: :ok | {:error, String.t()}
  def migrate(run, env), do: steps([deploy(:migrate)], run, env)

  # The programs come from the app's config, never from a Card or a user. `System.cmd/3` finds a program only through
  # PATH, never through `cd:`, so a program path such as `_build/prod/rel/conductor/bin/conductor` is expanded against
  # the run copy (conductor#190).
  # sobelow_skip ["CI.System"]
  defp steps(steps, run, env) do
    Enum.reduce_while(steps, :ok, fn [program | args] = step, :ok ->
      opts = [cd: run, env: env, stderr_to_stdout: true, into: IO.stream(:stdio, :line)]

      case System.cmd(in_run(program, run), args, opts) do
        {_out, 0} ->
          {:cont, :ok}

        {_out, code} ->
          {:halt,
           {:error, "#{Enum.join(step, " ")} failed with exit #{code}. Conductor does not start."}}
      end
    end)
  end

  defp in_run(program, run) do
    if String.contains?(program, "/"), do: Path.expand(program, run), else: program
  end

  defp deploy(key), do: Application.fetch_env!(:conductor, Conductor.Runtime.Deploy)[key]

  @doc """
  The env `env` with the secret key of the release: the one of the env, or the one of the key file
  `<HOME>/conductor/secret-key-base`, which the first start makes, mode 600 before the key goes in. `{:ok, env}`, or
  `{:error, reason}` that names the file.
  """
  @spec secret_key_base(%{String.t() => String.t()}) ::
          {:ok, %{String.t() => String.t()}} | {:error, String.t()}
  def secret_key_base(%{"SECRET_KEY_BASE" => key} = env) when key not in [nil, ""], do: {:ok, env}

  # The path comes from HOME of the workstation, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  def secret_key_base(env) do
    path = Path.join(env["HOME"], "conductor/secret-key-base")

    with {:error, :enoent} <- File.read(path),
         key = Base.encode64(:crypto.strong_rand_bytes(48)),
         :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(path, ""),
         :ok <- File.chmod(path, 0o600),
         :ok <- File.write(path, key <> "\n") do
      {:ok, Map.put(env, "SECRET_KEY_BASE", key)}
    else
      {:ok, key} ->
        {:ok, Map.put(env, "SECRET_KEY_BASE", String.trim(key))}

      {:error, why} ->
        {:error,
         "the key file #{path} was not read or written: #{:file.format_error(why)}. Conductor does not start."}
    end
  end
end
