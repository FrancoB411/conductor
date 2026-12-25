defmodule Conductor.Commands.ReportChangeTest do
  @moduledoc """
  ReportChange marks each comment that it writes, so Conductor never takes its own comment for one of a person
  (lib/conductor/commands/report_change.ex; conductor#696).
  """

  # Not async: the test names the Gitea module as the GitHost Adapter in the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Commands.ReportChange
  alias Conductor.Core.Facts.Comments
  alias Conductor.Core.Shortcuts
  alias Conductor.Scope

  test "the Reason of a move back, and a text with its own marker, are no comments of a person" do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    card = Twin.add_card()
    marked = "<!-- approved-input-changed input=label key=label:1 -->\nThe label changed."

    for text <- ["Moved back to Build: NoConflicts gave Fail.", marked],
        do: assert(ReportChange.run(Scope.system(), %{card: card, text: text}) == :ok)

    assert [moved_back, ^marked <> "\n\n<!-- signature=" <> _token] = Twin.comments(card)
    assert moved_back =~ "Moved back to Build: NoConflicts gave Fail."

    {:ok, comments} = Gitea.discussion(card, nil)
    assert Comments.of(card, comments).comments == []
  end

  test "the comment of a search that reads too much is no comment of a person" do
    comment = %{id: 1, body: Shortcuts.too_big("c0ffee1", 7), on: :card}
    assert Comments.of("c#1", [comment]).comments == []
  end
end
