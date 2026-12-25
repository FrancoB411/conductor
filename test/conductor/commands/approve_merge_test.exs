defmodule Conductor.Commands.ApproveMergeTest do
  @moduledoc """
  The merge approval names the approval that it belongs to (lib/conductor/commands/approve_merge.ex; conductor#760).
  """

  # Not async: the test names the Gitea module as the GitHost Adapter in the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Commands.ApproveMerge
  alias Conductor.Scope

  @approval "<!-- approved-input-changed input=approved key=approved:3 story=0c83430e810c label=irreversible named= -->"

  setup do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    card = Twin.add_card()
    {:ok, card: card, params: %{card: card, line: "merge #{card}"}}
  end

  test "it names the newest approval that Conductor signed", %{card: card, params: params} do
    :ok = GitHost.add_marker(card, @approval)
    :ok = Gitea.add_comment(card, String.replace(@approval, "approved:3", "approved:4"))

    assert ApproveMerge.run(Scope.system(), params) == :ok
    assert List.last(Twin.comments(card)) =~ "input=merge key=merge approval=approved:3 -->"
  end

  test "with no signed approval it writes nothing and fails, so Oban tries it again", %{
    card: card,
    params: params
  } do
    :ok = Gitea.add_comment(card, @approval)
    assert ApproveMerge.run(Scope.system(), params) == {:error, :no_approval}
    assert Twin.comments(card) == [@approval]
  end
end
