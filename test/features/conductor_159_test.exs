defmodule Conductor.Features.Conductor159Test do
  # Pending stub of card 159: a developer or their agent builds a new Conductor Adapter from the docs alone, proven by
  # a Hermes Agent Adapter for the Engineer that takes a reversible Card of a repo that is not Conductor to merged
  # (the TechLead's comment of 2026-12-05). The Card turns the stub into a Cabbage test first, then builds until it
  # passes (conductor#138, conductor#246).
  use Conductor.PendingFeature, file: "conductor-159.feature"

  # Card: https://git.dendral.net/dendral/conductor/issues/159
  # Design: guides/architecture/modules.md#7-conductoradapters-libconductoradapters (line 105): each AI Coding Tool is
  # one module of the AI Session Adapter, and a new tool needs only a new module; guides/architecture/tool-policy.md
  # (line 71): the new module turns the same policy into that tool's settings and hook.
  # Build: lib/conductor/adapters/ai_session/hermes_agent.ex (files in priv/adapters/hermes_agent/) starts, gives a Fresh
  # Start and tells a red CI to `hermes chat`; the config names it for a target repository (config/settings/);
  # dendral/bracewater is a target repository on the Conductor Board.
  # Prove: given the Hermes Agent module and a recorded run of one reversible Card of another repo (recorded GitHost
  # and Engineer Facts), when the Card moves into Build, then the Card reaches Done through the merge Command, with
  # no Owner Fact for the Card; the live proof is one real Bracewater Card, named on this Card.
  # Capacity: none. Laws: none.
  @tag card: 159
  pending "The Hermes Agent Adapter takes a Card of another repo to merged"
end
