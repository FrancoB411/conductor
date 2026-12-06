defmodule Conductor.Adapters.Engineer.ClaudeCode.FileFacts do
  @moduledoc """
  The file facts of one path that a tool call of a Card's Engineer names (guides/architecture/tool-policy.md,
  section 1; conductor#126): the tool policy lets an Engineer edit only a file of its Card's clone that git does not
  ignore.

  The path is resolved against the clone, as Claude Code resolves a relative path in the session's folder, and each
  link on the way is followed, so a link in the clone that points out of it counts as outside. A path that does not
  exist yet, such as a new file, resolves as far as its folders exist. Then `git check-ignore` says whether git
  ignores it there. git ignores no tracked file, so a tracked file that matches a pattern of `.gitignore` is allowed.
  """

  alias Conductor.Adapters.Engineer.ClaudeCode.Programs

  # The most links that one path may follow, as Linux allows (MAXSYMLINKS): a loop of links ends here.
  @max_links 40

  @doc "The file facts of `path` for the clone `clone`: inside it, ignored by git there, and the path relative to it."
  @spec of(Path.t(), String.t()) :: Conductor.Adapters.Engineer.file_facts()
  def of(clone, path) do
    clone = resolve(Path.expand(clone))
    full = resolve(Path.expand(path, clone))

    case Path.relative_to(full, clone) do
      ^full ->
        %{inside: false, ignored: false, relative: nil}

      relative ->
        %{inside: true, ignored: ignored?(clone, relative), relative: relative}
    end
  end

  # git answers 0 for an ignored path and 1 for any other. Any other answer, such as a clone that is no git repo, counts
  # as ignored: the policy then refuses the edit, the safe side.
  defp ignored?(clone, relative) do
    case Programs.run({:git, ["-C", clone, "check-ignore", "-q", "--", relative]}) do
      {:ok, _out} -> true
      {:error, {:git, 1, _out}} -> false
      {:error, _reason} -> true
    end
  end

  # The absolute path `path` with each link of its folders and its file followed.
  defp resolve(path), do: resolve(Path.split(path), [], @max_links)

  defp resolve([], done, _left), do: Path.join(Enum.reverse(done))

  defp resolve([part | rest], done, left) do
    current = Path.join(Enum.reverse([part | done]))

    case File.read_link(current) do
      {:ok, target} when left > 0 ->
        parent = Path.join(Enum.reverse(done))
        resolve(Path.split(Path.expand(target, parent)) ++ rest, [], left - 1)

      _not_a_link ->
        resolve(rest, [part | done], left)
    end
  end
end
