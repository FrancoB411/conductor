defmodule Conductor.Core.Lifecycle.Checks.NoShortcuts do
  @moduledoc """
  Passes when the code holds none of the shortcut tags that the Card fixes (conductor#198;
  guides/architecture/validation-and-review.md, section 6). The Card lists them on its `Fixes shortcuts:` lines, and the
  GitHost Sensor reads them into the `Shortcuts` Fact. A Card that lists no tag passes, with no Command: its Facts hold
  no `:shortcuts` key, or one with no listed tag (`Conductor.Core.Facts`).

  It waits on outside work: while no search of the newest commit for the listed tags exists, its fix Command searches
  (`:find_shortcuts`), once for each commit and list. The search posts the tags that stay on the Card. It passes when
  that search found none, gives Wait while no search of the newest commit and list exists (conductor#470), and gives
  Fail while a listed tag stays: no Command fixes it, so Conductor does not merge, and the Engineer removes the tag and
  pushes.

  The StateKeeper does not save the `:shortcuts` Fact with the other Facts of the Card. Right after a restart,
  this Check passes until the Sensor reads the Card again, but no merge comes before that read: the `:code_review` Fact
  is not saved either, so `CodeReviewPassed`, which comes after this Check, does not pass yet.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The listed tags and the newest search for them, and the newest commit of the pull request.
  @impl true
  def facts, do: [:shortcuts, :pull_request]

  @impl true
  def check(%{
        shortcuts: %{listed: listed, search: %{commit: head, listed: listed, stays: []}},
        pull_request: %{head: head}
      }),
      do: :pass

  def check(%{
        shortcuts: %{listed: listed, search: %{commit: head, listed: listed}},
        pull_request: %{head: head}
      }),
      do: :fail

  def check(%{shortcuts: %{listed: [_ | _]}}), do: :wait

  def check(_facts), do: :pass

  @impl true
  def fix, do: :find_shortcuts

  # It waits on the search, which its fix Command runs.
  @impl true
  def outside_work?, do: true
end
