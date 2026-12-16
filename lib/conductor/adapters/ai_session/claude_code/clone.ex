defmodule Conductor.Adapters.AISession.ClaudeCode.Clone do
  @moduledoc """
  The clone of one Card for the Claude Code Engineer (`ai_session/claude_code.ex`): the command that makes it
  (conductor#58).

  `file_facts/3` gives the facts of one file that the Engineer's tool call names: inside the clone, and ignored by git
  there (`ClaudeCode.FileFacts`, conductor#126).

  The Card's Linux user makes the clone in its home (conductor#107), so the clone lives and goes with that user. Each
  Card's Linux user lives only while its Card works (kept by `test/laws/every_work_end_deletes_the_user_test.exs` and
  `test/features/conductor_478_test.exs`). The work of a Card lives in its pushed branch and its pull request, not in
  the clone, so no clone stays for what it holds (docs/decisions/20261216002508-a-card-user-goes-with-its-card.md).

  **Bound:** one clone `<home>/<repo>-<n>` for each Card whose work goes on and whose Engineer started. A clone with its
  `deps` and `_build` holds about 250 MB (Fri 2026-12-04). After 1,000 Card runs, with 10 Cards at work, the homes hold
  10 clones, 2.5 GB (guides/architecture/capacity.md).

  **Remover:** the deletion of the Card's Linux user with its home and clone (`ClaudeCode.CardUser.delete/1`), by the
  Stop Command that every end of the Card's work picks (`Conductor.Core.CommandPicker.stop/1`, conductor#478).
  """

  alias Conductor.Adapters.AISession.ClaudeCode.FileFacts
  alias Conductor.Adapters.AISession.ClaudeCode.Programs
  alias Conductor.Adapters.AISession.ClaudeCode.SessionUser

  @doc """
  The command that clones `source` into `dir` as `user`, in a list; an empty list when `dir` holds a clone
  already.
  """
  @spec commands(String.t(), Path.t(), SessionUser.t()) :: [Programs.command()]
  def commands(source, dir, user) do
    if clone?(dir, user),
      do: [],
      else: [SessionUser.command(user, {:git, ["clone", "--quiet", source, dir]})]
  end

  @doc "The file facts of `path` in the clone `dir`, as its Linux user `user` reads them (`ClaudeCode.FileFacts`)."
  @spec file_facts(Path.t(), String.t(), SessionUser.t()) ::
          Conductor.Adapters.AISession.file_facts()
  def file_facts(dir, path, user), do: FileFacts.of(dir, path, user)

  defp clone?(dir, user), do: SessionUser.dir?(user, Path.join(dir, ".git"))
end
