defmodule Conductor.Adapters.AISession.ClaudeCode.CardFiles do
  @moduledoc """
  The writes into the home of a Card's Linux user (`ClaudeCode.CardUser`, conductor#107). The Card's user writes each
  file itself, as Conductor's user cannot open that home:

  - `put/4` sends the bytes on stdin, never in an argument that `ps` shows. The user writes them to a temporary file
    and renames it, so a reader never sees half a file.
  - `unpack/3` copies files of a folder of Conductor's user into the home, as one `tar` stream.

  A port cannot close the stdin of its program alone, so each command reads exactly as many bytes as Conductor sends,
  and ends with no end of file.

  **Bound:** the files of each Card's home; `ClaudeCode.CardHome` states them (guides/architecture/capacity.md).

  **Remover:** the removal of the Card's user with its home (`ClaudeCode.CardUser.delete/1`).
  """

  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Adapters.AISession.ClaudeCode.Programs

  # Bytes of each write to the stdin of a command.
  @chunk 65_536

  # The command of the Card's user that writes its stdin to the file $1 with mode $2: exactly $3 bytes.
  @put ~S|umask 077; mkdir -p "$(dirname "$1")" && head -c "$3" > "$1.new" && chmod "$2" "$1.new" && mv -f "$1.new" "$1"|
  # The command of the Card's user that unpacks a tar stream of $1 bytes from its stdin into its home.
  @unpack ~S(umask 077; head -c "$1" | tar -C "$HOME" -xpf -)

  @doc """
  Has the Linux user of `card` write `data` to the file `path` with `mode`, through a temporary file and a rename.
  `data` is iodata, or `{:file, source}` for a file of Conductor. The user makes the parent folders, mode 700.
  """
  @spec put(String.t(), Path.t(), iodata() | {:file, Path.t()}, non_neg_integer()) ::
          :ok | {:error, term()}
  def put(card, path, data, mode),
    do: feed(card, data, [@put, "sh", path, octal(mode)])

  @doc """
  Copies the files `files` of the folder `from` (paths in that folder; a folder with all it holds) to the same paths in
  the home of the Linux user of `card`, with their modes. Conductor packs them with `tar`, and the Card's user unpacks
  them.
  """
  @spec unpack(String.t(), Path.t(), [Path.t()]) :: :ok | {:error, term()}
  def unpack(_card, _from, []), do: :ok

  # The paths come from the app's config, never from a Card or a user.
  # sobelow_skip ["CI.System"]
  def unpack(card, from, files) do
    case System.cmd("tar", ["-C", from, "-cf", "-", "--" | files]) do
      {archive, 0} -> feed(card, archive, [@unpack, "sh"])
      {_out, code} -> {:error, {:tar, code, "tar could not pack #{inspect(files)}"}}
    end
  end

  # Runs `sh -c script` as the Card's user with `data` on its stdin, and the size of `data` as its last argument.
  defp feed(card, data, [script | args]) do
    {:as, sudo_args, _command} = CardUser.command(card, {:sh, []})

    port =
      Port.open({:spawn_executable, System.find_executable("sudo")}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        cd: "/",
        args: sudo_args ++ [Programs.path(:sh), "-c", script | args] ++ ["#{size(data)}"]
      ])

    # A program that ends before it reads every byte breaks the pipe, and the port ends: unlinked, it ends alone, and
    # its monitor says why, so the caller gets an error and lives on.
    Process.unlink(port)
    ref = Port.monitor(port)
    send_data(port, data)
    result = await(port, ref, [])
    Process.demonitor(ref, [:flush])
    result
  end

  # The mode as chmod takes it: three octal digits.
  defp octal(mode), do: "#{div(mode, 64)}#{div(rem(mode, 64), 8)}#{rem(mode, 8)}"

  defp size({:file, source}), do: File.stat!(source).size
  defp size(data), do: IO.iodata_length(data)

  # The source is Conductor's own `claude` program or a script of this release, never text of a Card or a request.
  # sobelow_skip ["Traversal.FileModule"]
  defp send_data(port, {:file, source}),
    do: for(chunk <- File.stream!(source, @chunk), do: send_data(port, chunk))

  # A program that ended early closed the port: its exit status says why.
  defp send_data(port, data) do
    Port.command(port, data)
  rescue
    ArgumentError -> :closed
  end

  defp await(port, ref, out) do
    receive do
      {^port, {:data, data}} ->
        await(port, ref, [out, data])

      {^port, {:exit_status, 0}} ->
        :ok

      {^port, {:exit_status, code}} ->
        {:error, {:sh, code, IO.iodata_to_binary(out)}}

      {:DOWN, ^ref, :port, ^port, reason} ->
        {:error, {:sh, reason, IO.iodata_to_binary(out)}}
    end
  end
end
