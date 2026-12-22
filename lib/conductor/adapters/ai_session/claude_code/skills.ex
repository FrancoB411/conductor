defmodule Conductor.Adapters.AISession.ClaudeCode.Skills do
  @moduledoc """
  Copies each skill of dendral/guides at master into the skills folder of one session (conductor#624;
  guides/architecture/tool-policy.md, section 2). A skill is a folder `skills/<name>/` of dendral/guides that holds a
  `SKILL.md`. Claude Code reads the skills of the session's Linux user from `~/.claude/skills/` (`Place.skills/1`) when
  a session starts.

  `ClaudeCode.SkillsFolder` marks each folder that Conductor writes, with a digest of the skill's files. The marker decides
  what the copy does with a folder:

  - **No marker:** Conductor did not write the skill, so it never changes or removes the folder, also when dendral/guides
    holds a skill of that name.
  - **The digest of master:** the skill is current, so the copy writes nothing. The archive names no commit, so the
    digest compares. The same commit always gives the same digest, and a change of any file gives another one.
  - **Another digest:** the copy writes the skill again, with no file of the older copy.
  - **A name that dendral/guides no longer holds:** the copy removes the folder.

  A session starts with or without its skills: a failed read or write logs one warning, and the session keeps the skills
  that it held. An archive with no file at all counts as a failed read, so it removes nothing.

  **Bound:** one folder for each skill of dendral/guides and each session, a few KB each. After 1,000 Card runs, only
  the homes of the Cards at work and the TechLead's folder hold them (guides/architecture/capacity.md).

  **Remover:** the next copy removes a skill that dendral/guides no longer holds. A Card's skills go with the home of
  its Linux user (`ClaudeCode.CardUser.delete/1`).
  """

  alias Conductor.Adapters.AISession.ClaudeCode.Place
  alias Conductor.Adapters.AISession.ClaudeCode.SkillsFolder
  alias Conductor.Adapters.GitHost

  require Logger

  @guides_repo "guides"

  @doc """
  Makes the skills folder of `session` hold each skill of dendral/guides at master, and none that Conductor wrote and
  dendral/guides no longer holds. A failure logs one warning: no start of a session waits on a skill.
  """
  @spec write(Place.session()) :: :ok
  def write(session) do
    case read_guides(fn -> GitHost.archive(@guides_repo, "master") end) do
      {:ok, [_file | _files] = files} -> session |> copy(skills(files)) |> report(session)
      {:ok, []} -> report({:error, {:read, "the archive holds no file"}}, session)
      error -> report(error, session)
    end
  end

  # The Gitea Adapter raises when Gitea does not answer.
  defp read_guides(read) do
    with {:error, reason} <- read.(), do: {:error, {:read, reason}}
  rescue
    error -> {:error, {:read, Exception.message(error)}}
  catch
    :exit, reason -> {:error, {:read, reason}}
  end

  # The skills of `files`, by name: the files of each folder `skills/<name>/` that holds a SKILL.md, each
  # `{path in the folder, text}`.
  defp skills(files) do
    by_name =
      for {"skills/" <> path, text} <- files,
          [name, file] <- [String.split(path, "/", parts: 2)] do
        {name, {file, text}}
      end

    by_name
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Map.filter(fn {_name, files} -> List.keymember?(files, "SKILL.md", 0) end)
  end

  defp copy(session, skills) do
    with {:ok, held} <- SkillsFolder.held(session),
         gone = for({name, {:ours, _digest}} <- held, not is_map_key(skills, name), do: name),
         :ok <- each(gone, &SkillsFolder.remove(session, &1)),
         do: each(skills, fn {name, files} -> update(session, name, files, held[name]) end)
  end

  # Writes the skill `name` when the session lacks it, or holds an older copy that Conductor wrote.
  defp update(session, name, _files, :theirs),
    do: Logger.info("Conductor left #{name} of #{inspect(session)}: not its own skill.")

  defp update(session, name, files, held) do
    digest = digest(files)
    if held == {:ours, digest}, do: :ok, else: put(session, name, files, digest)
  end

  # It reads the commit before the write removes the older copy, so a failed read keeps that copy.
  defp put(session, name, files, digest) do
    with {:ok, commit} <- commit(name),
         do: SkillsFolder.put(session, name, files, commit, digest)
  end

  # The commit of dendral/guides that last changed the skill's SKILL.md.
  defp commit(name) do
    read_guides(fn ->
      with {:ok, %{commit: commit}} <-
             GitHost.file(@guides_repo, "master", "skills/#{name}/SKILL.md"),
           do: {:ok, commit || "unknown"}
    end)
  end

  defp digest(files) do
    :sha256
    |> :crypto.hash(:erlang.term_to_binary(Enum.sort(files)))
    |> Base.encode16(case: :lower)
  end

  # Runs `fun` on each item, and stops at the first that fails.
  defp each(items, fun) do
    Enum.reduce_while(items, :ok, fn item, :ok ->
      case fun.(item) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp report(:ok, _session), do: :ok

  defp report({:error, {:read, reason}}, session),
    do:
      Logger.warning(
        "Conductor could not read dendral/#{@guides_repo} at master for the skills of #{inspect(session)}: " <>
          "#{inspect(reason)}. The session keeps the skills that it held."
      )

  defp report({:error, reason}, session),
    do:
      Logger.warning(
        "Conductor could not write the skills of #{inspect(session)}: #{inspect(reason)}. " <>
          "The next start of the session copies them again."
      )
end
