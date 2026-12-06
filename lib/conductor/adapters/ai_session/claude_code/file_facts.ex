defmodule Conductor.Adapters.AISession.ClaudeCode.FileFacts do
  @moduledoc """
  The file facts of one path that a tool call of a Card's Engineer names (guides/architecture/tool-policy.md,
  section 1; conductor#126): the tool policy lets an Engineer edit only a file of its Card's clone that git does not
  ignore.

  The path is resolved against the clone, as Claude Code resolves a relative path in the session's folder, and each
  link on the way is followed (`realpath -m`), so a link in the clone that points out of it counts as outside. A path
  that does not exist yet, such as a new file, resolves as far as its folders exist. Then `git check-ignore` says
  whether git ignores it there. git ignores no tracked file, so a tracked file that matches a pattern of `.gitignore`
  is allowed.

  The Linux user of the session runs both programs (`ClaudeCode.SessionUser`, conductor#107): the clone is in that
  user's private home, so only that user sees its links and its files.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.SessionUser

  @doc """
  The file facts of `path` for the clone `clone` of the Linux user `user`: inside it, ignored by git there, and the
  path relative to it.
  """
  @spec of(Path.t(), String.t(), SessionUser.t()) :: Conductor.Adapters.AISession.file_facts()
  def of(clone, path, user) do
    clone = Path.expand(clone)

    with {:ok, out} <-
           SessionUser.run(user, {:realpath, ["-m", "--", clone, Path.expand(path, clone)]}),
         [real_clone, full] <- String.split(out, "\n", trim: true),
         relative when relative != full <- Path.relative_to(full, real_clone) do
      %{inside: true, ignored: ignored?(real_clone, relative, user), relative: relative}
    else
      # A path outside the clone, or one that `realpath` cannot resolve, such as a loop of links: outside, the safe
      # side for an edit.
      _outside -> %{inside: false, ignored: false, relative: nil}
    end
  end

  # git answers 0 for an ignored path and 1 for any other. Any other answer, such as a clone that is no git repo, counts
  # as ignored: the policy then refuses the edit, the safe side.
  defp ignored?(clone, relative, user) do
    case SessionUser.run(user, {:git, ["-C", clone, "check-ignore", "-q", "--", relative]}) do
      {:ok, _out} -> true
      {:error, {:git, 1, _out}} -> false
      {:error, _reason} -> true
    end
  end
end
