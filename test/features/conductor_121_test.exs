defmodule Conductor.Features.Conductor121Test do
  # Pending stubs of card 121: Conductor knows from the Engineer's hooks if it is working, idle or asking, with no
  # state file (the EngineerState Sensor). A Draft: the TechLead designs it before Build. The Card turns each stub
  # into a Cabbage test first, then builds until it passes (conductor#138).
  use Conductor.PendingFeature, file: "conductor-121.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/121
  # Design: guides/architecture/loop-and-state.md#3-sensors (line 75), "The EngineerState Sensor reads AI sessions";
  # guides/architecture/tool-policy.md#5-the-events (line 118): the hook call is also a session event.
  # Build: lib/conductor/inputs/sensors/engineer_state/ (a push Sensor behind the API, which only the API calls), the
  # hook route of lib/conductor/inputs/api/hook_route.ex hands it each authenticated webhook of an Engineer's AI Coding
  # Tool, and the StateKeeper records each Wait and Delay of the Engineer from the Facts; remove the state file and the
  # shortcut tags that name this Card in lib/conductor/adapters/ai_session/claude_code.ex and claude_code/settings.ex.
  # Prove: given an Engineer whose session shows a question to the Owner (a recorded Notification hook), when a
  # subagent tool of the same session ends (a recorded PostToolUse hook), then the StateKeeper still records the
  # Engineer as asking.
  # Capacity: the Sensor keeps the Fact with the newest time and drops older Facts; the Card sets the bound. Laws: none.
  @tag card: 121
  pending "An Engineer that asks the Owner stays asking"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/121
  # Design: guides/architecture/loop-and-state.md#3-sensors (line 75): the Sensor keeps the Fact with the newest time;
  # guides/architecture/loop-and-state.md#4-the-statekeeper (line 79): one StateKeeper records all Facts.
  # Build: each hook carries its time, and the Sensor orders the Facts by it before the StateKeeper records them.
  # Prove: given two hooks of one session sent at the same time (two concurrent requests to the API in the test), when
  # each reports its state, then the StateKeeper records both states in the order of their times and loses none.
  # Capacity: as above. Laws: none.
  @tag card: 121
  pending "Two hooks at once lose no state"
end
