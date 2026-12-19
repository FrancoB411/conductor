defmodule Conductor.Architecture.ProgressMotionNoTimerTest do
  @moduledoc """
  Keeps a Success Criterion of conductor#569: each motion of the Progress page starts from an event and ends itself,
  so neither script of the motion calls a timer. A merged Lane card leaves when its slides end, not after a fixed time.
  """

  use ExUnit.Case, async: true

  @scripts ["assets/js/progress_motion.js", "assets/js/lane_stack.js"]

  test "neither script of the motion of the Progress page calls setTimeout or setInterval" do
    for script <- @scripts do
      code = File.read!(script)
      assert code =~ "animate(", "#{script} plays its motion with the Web Animations API"
      refute code =~ ~r/\bset(Timeout|Interval)\s*\(/, "#{script} calls a timer"
    end
  end
end
