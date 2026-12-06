defmodule Conductor.Adapters.AISession.ClaudeCode.SessionUser do
  @moduledoc """
  Runs the commands, and reads and writes the files, of one Claude Code session as the Linux user that owns them
  (conductor#107):

  - `{:card, card}`: the Linux user of the Card, `card-<repo>-<n>` (`ClaudeCode.CardUser`). Each Engineer that
    Conductor starts runs as it.
  - `:conductor`: the Linux user of Conductor. The TechLead's session runs as it, and so does each Engineer that a copy
    of Conductor before conductor#107 started.

  A write goes through a temporary file and a rename, so a reader never sees half a file.

  **Bound:** the files that its callers name: each caller states the bound of its own files
  (`ClaudeCode.Settings`, `ClaudeCode.SessionSettings`; guides/architecture/capacity.md).

  **Remover:** each caller's remover; a Card's files go with the home of its Linux user.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.CardFiles
  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Adapters.AISession.ClaudeCode.Programs

  @typedoc "The Linux user of a session: Conductor's own, or a Card's."
  @type t :: :conductor | {:card, String.t()}

  @doc "`command`, run as `user`."
  @spec command(t(), {atom(), [String.t()]}) :: Programs.command()
  def command(:conductor, command), do: command
  def command({:card, card}, command), do: CardUser.command(card, command)

  @doc "Runs `command` as `user`."
  @spec run(t(), {atom(), [String.t()]}) ::
          {:ok, String.t()} | {:error, {atom(), non_neg_integer(), String.t()}}
  def run(user, command), do: Programs.run(command(user, command))

  @doc "The text of the file `path`, or `{:error, :enoent}` when it is not there."
  @spec read(t(), Path.t()) :: {:ok, String.t()} | {:error, term()}
  # The path comes from the app's config and a Card's repo and number, never from other text of a request.
  # sobelow_skip ["Traversal.FileModule"]
  def read(:conductor, path), do: File.read(path)
  def read({:card, card}, path), do: CardUser.read(card, path)

  @doc "Writes `data` to the file `path` with `mode`, and makes its folder when it is not there."
  @spec write(t(), Path.t(), iodata(), non_neg_integer()) :: :ok | {:error, term()}
  # sobelow_skip ["Traversal.FileModule"]
  def write(:conductor, path, data, mode) do
    temporary = path <> ".conductor"

    with :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(temporary, data),
         :ok <- File.chmod(temporary, mode),
         do: File.rename(temporary, path)
  end

  def write({:card, card}, path, data, mode), do: CardFiles.put(card, path, data, mode)

  @doc "Makes the folder `path` of `user`, with its parents, when it is not there."
  @spec make_dir(:conductor, Path.t()) :: :ok | {:error, File.posix()}
  # sobelow_skip ["Traversal.FileModule"]
  def make_dir(:conductor, path), do: File.mkdir_p(path)

  @doc "True when `path` is a folder that `user` sees."
  @spec dir?(t(), Path.t()) :: boolean()
  def dir?(:conductor, path), do: File.dir?(path)
  def dir?(user, path), do: match?({:ok, _out}, run(user, {:test, ["-d", path]}))
end
