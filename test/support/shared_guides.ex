defmodule Conductor.SharedGuides do
  @moduledoc """
  Test helpers for the shared guides of dendral/guides (conductor#55).

  A local git repo stands in for dendral/guides, and `start_hook/2` runs the real start hook of `.claude/settings.json`
  against it. `agents_md/1` reads the three tables of AGENTS.md (what, why, how), one cell for each level.
  """

  @guides "https://git.dendral.net/dendral/guides/src/branch/master/"
  @levels %{"Universal" => :universal, "Stack" => :stack, "Repo" => :repo, "Task" => :task}
  @tables %{"What you do" => :what, "Why you do it" => :why, "How you do it" => :how}
  @placement "Where a new piece of information goes"

  # The files of a guide of dendral/guides: Conductor keeps no copy of them.
  @copies ~w(.claude/skills/writing-style-guide/SKILL.md .claude/skills/card-writing-guide/SKILL.md engineering-guidelines.md)
  @copy_names ~w(communication-style-guide.md card-writing-guide.md how-we-work.md goals.md decision-log.md)

  @doc "The Gitea link of a file of dendral/guides, as AGENTS.md writes it."
  def guides_url(file), do: @guides <> file

  @doc "Makes a bare git repo in `dir` with `files` on master, as dendral/guides. Returns its path."
  def origin(dir, files) do
    origin = Path.join(dir, "guides.git")
    git(dir, ["init", "--quiet", "--bare", "--initial-branch=master", origin])
    change(origin, dir, files)
    origin
  end

  @doc "Commits `files` to master of `origin`, as the Owner's merged pull request does."
  def change(origin, dir, files) do
    work = Path.join(dir, "work-#{System.unique_integer([:positive])}")
    git(dir, ["clone", "--quiet", origin, work])
    for {name, text} <- files, do: File.write!(Path.join(work, name), text)
    git(work, ["add", "-A"])
    git(work, ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "--quiet", "-m", "change"])
    git(work, ["push", "--quiet", "origin", "HEAD:master"])
    File.rm_rf!(work)
  end

  @doc "Runs the SessionStart command of `.claude/settings.json` with `origin` as dendral/guides. Returns {output, status}."
  def start_hook(origin, cache) do
    %{"hooks" => %{"SessionStart" => [%{"hooks" => [%{"command" => command}]}]}} =
      Jason.decode!(File.read!(".claude/settings.json"))

    System.cmd("bash", ["-c", command],
      env: [{"CLAUDE_PROJECT_DIR", File.cwd!()}, {"GUIDES_REPO", origin}, {"GUIDES_CACHE", cache}],
      stderr_to_stdout: true
    )
  end

  @doc "The files under `root` that copy a guide of dendral/guides."
  def copies(root) do
    # tmp/ holds the caches that the tests of the start hook write; deps/ and _build/ are not the repo's files.
    named =
      Path.join(root, "**/*.md")
      |> Path.wildcard()
      |> Enum.map(&Path.relative_to(&1, root))
      # Enum.member?/2, not `in`: `in` on a list compiles to a case that :cover cannot instrument (Elixir 1.20).
      |> Enum.reject(&Enum.member?(["tmp", "deps", "_build", "node_modules"], hd(Path.split(&1))))
      |> Enum.filter(&Enum.member?(@copy_names, Path.basename(&1)))

    Enum.filter(@copies, &File.exists?(Path.join(root, &1))) ++ named
  end

  @doc """
  Reads AGENTS.md: for each table (`:what`, `:why`, `:how`), the text and the links of each level, and the links of
  its section on where a new piece of information goes.
  """
  def agents_md(text) do
    sections = sections(text)

    tables =
      for {heading, key} <- @tables, into: %{} do
        {key, cells(Map.get(sections, heading, ""))}
      end

    Map.merge(tables, %{text: text, placement_links: links(Map.get(sections, @placement, ""))})
  end

  defp sections(text) do
    for [heading, body] <-
          Regex.scan(~r/^## (.+)\n((?:(?!^## ).*\n?)*)/m, text, capture: :all_but_first),
        into: %{},
        do: {String.trim(heading), body}
  end

  defp cells(table) do
    for line <- String.split(table, "\n"),
        [_, level, cell] <- [Regex.run(~r/^\| (\w+) \| (.*) \|\z/, line)],
        key = @levels[level],
        key != nil,
        reduce: %{} do
      acc -> Map.merge(acc, %{key => cell, :"#{key}_links" => links(cell)})
    end
  end

  defp links(text), do: for([_, target] <- Regex.scan(~r/\]\(([^)]+)\)/, text), do: target)

  defp git(dir, args) do
    {_, 0} = System.cmd("git", args, cd: dir, stderr_to_stdout: true)
  end
end
