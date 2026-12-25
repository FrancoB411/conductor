defmodule Conductor.Runtime.StateKeeper.SessionIdsTest do
  # conductor#764, the rule "A late hook of an older session changes no state" (guides/architecture/loop-and-state.md,
  # section 3).
  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.EngineerHook
  alias Conductor.Runtime.StateKeeper.SessionIds

  @t0 ~U[2026-12-25 19:53:19Z]
  @card "conductor#7"

  defp hook(id, seconds, name \\ "PostToolUse"),
    do: %EngineerHook{session: @card, session_id: id, hook: name, at: at(seconds)}

  defp at(seconds), do: DateTime.add(@t0, seconds)

  # The ids after `hooks`, none of which is late.
  defp take(ids \\ %{}, hooks) do
    Enum.reduce(hooks, ids, fn hook, ids ->
      assert {:ok, ids} = SessionIds.take(ids, hook)
      ids
    end)
  end

  test "Zero: a hook with no id is never late, and leaves no id" do
    assert take([hook(nil, 0)]) == %{}
    assert {:ok, _ids} = [hook("a", 0)] |> take() |> SessionIds.take(hook(nil, 1))
    assert SessionIds.ended(%{}, @card, at(0)) == %{}
  end

  test "One: each hook of the session that runs counts" do
    take([hook("a", 0), hook("a", 1), hook("a", 500)])
  end

  test "Many: the first hook of a newer session ends the older one, also after a /clear" do
    ids = take([hook("a", 0), hook("b", 60)])
    assert SessionIds.take(ids, hook("a", 61)) == :late
    take(ids, [hook("b", 62), hook("c", 90), hook("c", 91)])
  end

  test "a hook of an ended session is late, before and after the first hook of the newer one" do
    ids = [hook("a", 0)] |> take() |> SessionIds.ended(@card, at(5))
    assert SessionIds.take(ids, hook("a", 6)) == :late
    assert ids |> take([hook("b", 7)]) |> SessionIds.take(hook("a", 8)) == :late
  end

  test "Boundaries: a hook is late less than 10 seconds after the end, and then its session goes on" do
    ids = [hook("a", 0)] |> take() |> SessionIds.ended(@card, at(5))
    assert SessionIds.take(ids, hook("a", 14)) == :late
    take(ids, [hook("a", 15), hook("a", 16)])
  end

  test "a person resumes an old session: its SessionStart is never late, and its next hooks count" do
    ids = take([hook("a", 0), hook("b", 1)])
    ids = take(ids, [hook("a", 2, "SessionStart"), hook("a", 3)])
    assert SessionIds.take(ids, hook("b", 4)) == :late
  end

  test "a session that ended resumes within 10 seconds: each hook after its SessionStart counts" do
    ids = [hook("a", 0)] |> take() |> SessionIds.ended(@card, at(5))
    take(ids, [hook("a", 6, "SessionStart"), hook("a", 7), hook("a", 8)])
  end

  test "a SessionEnd Fact after the first hook of the newer session ends only the older one" do
    ids = [hook("a", 0), hook("b", 60)] |> take() |> SessionIds.ended(@card, at(61))
    take(ids, [hook("b", 62)])
    assert SessionIds.take(ids, hook("a", 62)) == :late

    # The newer session ends later, or no longer runs.
    assert ids |> SessionIds.ended(@card, at(70)) |> SessionIds.take(hook("b", 71)) == :late
    assert ids |> SessionIds.keep_running([], at(63)) |> SessionIds.take(hook("b", 64)) == :late
  end

  test "an Engineers Fact ends each session that does not run, and removes it once no hook of it can be late" do
    ids = take([hook("a", 0)])
    assert SessionIds.keep_running(ids, [@card], at(100)) == ids

    ended = SessionIds.keep_running(ids, [], at(100))
    assert SessionIds.take(ended, hook("a", 101)) == :late
    assert SessionIds.keep_running(ended, [], at(109)) == ended
    assert SessionIds.keep_running(ended, [], at(110)) == %{}
  end

  test "Exceptions: before the first Clock Fact, nothing ends" do
    ids = take([hook("a", 0)])
    assert SessionIds.ended(ids, @card, nil) == ids
    assert SessionIds.keep_running(ids, [], nil) == ids
  end
end
