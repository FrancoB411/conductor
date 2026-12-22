defmodule Conductor.Adapters.AISession.ClaudeCode.SkillsFolder do
  @moduledoc """
  The skills folder of the Linux user of one session, `~/.claude/skills/` (`Place.skills/1`, conductor#624): which skills
  it holds, and the write and the removal of one skill of Conductor. `ClaudeCode.Skills` decides which ones.

  Each folder that Conductor writes holds the marker file `.conductor-skill`, one line: the commit of dendral/guides that
  last changed the `SKILL.md`, then a digest of the skill's files. A write puts the marker first, with no digest, and
  again at the end. So a write that stops halfway stays Conductor's, and the next copy repairs it.

  The archive of dendral/guides gives no file mode, so each file gets mode 644: a skill runs its script through the
  script's program.

  **Bound:** one folder for each skill of dendral/guides and each session, as `ClaudeCode.Skills` states.

  **Remover:** `remove/2`, and the removal of the Card's Linux user with its home.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.Place
  alias Conductor.Adapters.AISession.ClaudeCode.SessionUser

  require Logger

  @marker ".conductor-skill"

  # Prints one line for each entry of the folder $1: its name, a tab, then `theirs` with no marker file $2, or `ours`, a
  # tab and the text of the marker. A folder that is not there prints nothing.
  @list ~S"""
  for entry in "$1"/*; do
    [ -e "$entry" ] || [ -L "$entry" ] || continue
    if [ -f "$entry/$2" ]; then
      printf '%s\tours\t%s\n' "${entry##*/}" "$(cat "$entry/$2")"
    else
      printf '%s\ttheirs\n' "${entry##*/}"
    fi
  done
  """

  @doc """
  The entries of the skills folder of `session`, by name: `:theirs` for one that Conductor did not write, or `{:ours,
  digest}` with the digest of the files that Conductor wrote. No folder holds no entry.
  """
  @spec held(Place.session()) ::
          {:ok, %{String.t() => :theirs | {:ours, String.t()}}} | {:error, term()}
  def held(session) do
    list = {:sh, ["-c", @list, "sh", Place.skills(session), @marker]}

    with {:ok, out} <- SessionUser.run(Place.user(session), list),
         do: {:ok, out |> String.split("\n", trim: true) |> Map.new(&entry/1)}
  end

  defp entry(line) do
    case String.split(line, "\t") do
      [name, "ours", marker] -> {name, {:ours, marker |> String.split(" ") |> List.last()}}
      [name | _theirs] -> {name, :theirs}
    end
  end

  @doc """
  Writes the skill `name` with `files`, each `{path in the folder, text}`, in place of the older copy of Conductor, and
  marks it with `commit` and `digest`. The caller read with `held/1` that the folder is Conductor's or is not there.
  """
  @spec put(Place.session(), String.t(), [{String.t(), binary()}], String.t(), String.t()) ::
          :ok | {:error, term()}
  def put(session, name, files, commit, digest) do
    with :ok <- delete(session, name),
         marked =
           [{@marker, "#{commit} unfinished\n"} | files] ++ [{@marker, "#{commit} #{digest}\n"}],
         :ok <- write(session, Path.join(Place.skills(session), name), marked),
         do:
           Logger.info("Conductor wrote the skill #{name} at #{commit} for #{inspect(session)}.")
  end

  @doc "Removes the skill `name`, which Conductor wrote, from the skills folder of `session`."
  @spec remove(Place.session(), String.t()) :: :ok | {:error, term()}
  def remove(session, name) do
    with :ok <- delete(session, name),
         do: Logger.info("Conductor removed its skill #{name} for #{inspect(session)}.")
  end

  defp delete(session, name) do
    path = Path.join(Place.skills(session), name)
    with {:ok, _out} <- SessionUser.run(Place.user(session), {:rm, ["-rf", "--", path]}), do: :ok
  end

  # Writes each file in order, and stops at the first that fails.
  defp write(_session, _path, []), do: :ok

  defp write(session, path, [{file, text} | files]) do
    with :ok <- SessionUser.write(Place.user(session), Path.join(path, file), text, 0o644),
         do: write(session, path, files)
  end
end
