defmodule Conductor.Commands.PostChecksTest do
  @moduledoc """
  PostChecks posts the result of each Check on the newest commit of a Card's pull request through the GitHost Adapter
  (lib/conductor/commands/post_checks.ex; conductor#54).
  """

  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Commands.PostChecks
  alias Conductor.Scope

  @checks [
    %{"check" => "PullRequestOpen", "result" => "pass"},
    %{"check" => "CIGreen", "result" => "fail"},
    %{"check" => "CIEnded", "result" => "wait"}
  ]

  setup do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    card = Twin.add_card()
    Twin.open_pull_request(card, "c0ffee1")
    {:ok, card: card}
  end

  test "the system Scope posts each Check as one commit status", %{card: card} do
    assert PostChecks.run(Scope.system(), %{card: card, head: "c0ffee1", checks: @checks}) == :ok

    assert Twin.statuses(card) == %{
             "conductor/PullRequestOpen" => "success",
             "conductor/CIGreen" => "failure",
             "conductor/CIEnded" => "pending"
           }
  end

  test "a failed post stops the Command, so Oban runs it again", %{card: card} do
    Twin.fail(card, :post_status, 500)

    assert {:error, _why} =
             PostChecks.run(Scope.system(), %{card: card, head: "c0ffee1", checks: @checks})

    assert Twin.statuses(card) == %{}
  end

  test "an Engineer's Scope may not post the Checks of a Card", %{card: card} do
    engineer = %Scope{account: "engineer-1", role: :engineer}

    assert PostChecks.run(engineer, %{card: card, head: "c0ffee1", checks: @checks}) ==
             {:error, :unauthorized}

    assert Twin.status_posts(card) == 0
  end
end
