defmodule Conductor.Runtime.StateKeeper.GrantsTest do
  # conductor#675: `Grants.give_back/2` makes the grant of a stopped move into Build live again. These tests try each
  # state where it gives nothing back (guides testing.md, "The Data States"): the grant is still live, the Card has
  # another live grant, the Owner withdrew the grant, its time ran out, the move failed, the run is of another Command,
  # and the run carries no grant.
  use Conductor.DataCase, async: false

  alias Conductor.Runtime.StateKeeper.Grants
  alias Conductor.Runtime.Storage.Grant

  @account "tech-lead"
  @card "conductor#661"
  @at 1_000
  @expires_at 2_000

  defp grant!(fields \\ %{}) do
    {:ok, grant} =
      Grants.grant(
        Map.merge(
          %{
            account: @account,
            rule: "move_into_build",
            card: @card,
            count: 1,
            line: "start #{@card}",
            granted_by: "owner",
            via: "tech lead chat",
            expires_at: @expires_at
          },
          fields
        ),
        @at
      )

    grant
  end

  # The grant spent by the route: its one use ends it at `count`.
  defp spent! do
    grant = grant!()
    Grants.use(grant.id, %{tool: "conductor", command: "move_into_build"}, @at + 1)
  end

  defp run(
         grant_id,
         result \\ "stopped: {:not_in_project, \"Conductor\"}",
         command \\ "move_into_build"
       ),
       do: %{command: command, result: result, args: %{"grant" => grant_id}}

  defp reload(grant), do: Repo.get!(Grant, grant.id)

  test "a stopped move gives its spent grant back, live with its first time limit" do
    spent = spent!()
    assert %{ended_why: "count", count: 0} = spent

    assert :ok = Grants.give_back(run(spent.id), @at + 2)

    assert %{ended_why: nil, ended_at: nil, count: 1, expires_at: @expires_at} = reload(spent)
    assert {[%{id: id}], []} = Grants.live(@account, @at + 3)
    assert id == spent.id
  end

  test "a grant that is still live gets no second use" do
    live = grant!(%{count: 2})

    assert :ok = Grants.give_back(run(live.id), @at + 2)

    assert %{ended_why: nil, count: 2} = reload(live)
  end

  test "a Card with another live grant keeps the spent grant ended" do
    spent = spent!()
    other = grant!()

    assert :ok = Grants.give_back(run(spent.id), @at + 2)

    assert %{ended_why: "count", count: 0} = reload(spent)
    assert {[%{id: id}], []} = Grants.live(@account, @at + 3)
    assert id == other.id
  end

  test "a grant that the Owner withdrew stays ended" do
    grant = grant!(%{count: 2})
    Grants.use(grant.id, %{tool: "conductor", command: "move_into_build"}, @at + 1)
    [withdrawn] = Grants.withdraw(@account, @at + 2)

    assert :ok = Grants.give_back(run(withdrawn.id), @at + 3)

    assert %{ended_why: "withdraw", count: 1} = reload(withdrawn)
    assert {[], []} = Grants.live(@account, @at + 4)
  end

  test "a grant whose time ran out stays ended" do
    spent = spent!()

    assert :ok = Grants.give_back(run(spent.id), @expires_at)

    assert %{ended_why: "count", count: 0} = reload(spent)
  end

  test "a failed move keeps its grant spent, as Oban tries it again" do
    spent = spent!()

    assert :ok = Grants.give_back(run(spent.id, "failed: timeout"), @at + 2)

    assert %{ended_why: "count", count: 0} = reload(spent)
  end

  test "a done move keeps its grant spent" do
    spent = spent!()

    assert :ok = Grants.give_back(run(spent.id, "Moved into Build"), @at + 2)

    assert %{ended_why: "count", count: 0} = reload(spent)
  end

  test "a stopped run of another Command gives nothing back" do
    spent = spent!()

    assert :ok = Grants.give_back(run(spent.id, "stopped: no", "approve_merge"), @at + 2)

    assert %{ended_why: "count", count: 0} = reload(spent)
  end

  test "a run with no grant, or with no time of the Clock, changes nothing" do
    spent = spent!()

    assert :ok =
             Grants.give_back(
               %{command: "move_into_build", result: "stopped: no", args: %{}},
               @at + 2
             )

    assert :ok = Grants.give_back(run(spent.id), nil)
    assert :ok = Grants.give_back(run(spent.id + 1_000), @at + 2)

    assert %{ended_why: "count", count: 0} = reload(spent)
  end
end
