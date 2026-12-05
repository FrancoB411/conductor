defmodule Conductor.Features.Conductor222Test do
  # Pending stub of card 222: a refusal by the AI Coding Tool's own guard of a command that the Card names becomes a
  # Wait for the TechLead, so it never stops the Card in silence. The Card turns the stub into a Cabbage test first,
  # then builds until it passes (conductor#138). The Owner approves the new design before Build.
  use Conductor.PendingFeature, file: "conductor-222.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/222
  # Design: guides/architecture/tool-policy.md#3-the-hook (line 74): the hook sends each command to the API, and a
  # refused command names its tool; guides/architecture/card-lifecycle.md#4-fixes (line 227), "An act by a role": the
  # TechLead's to-do list shows the task. The refusal of the classifier is outside Conductor's policy: Conductor only
  # detects it and reports it.
  # Build: the Engineer hook reports a refusal of the classifier as a Fact through the hook route of the API
  # (lib/conductor/inputs/api/hook_route.ex; the hooks of card 121 if built first), and the StateKeeper records one
  # Wait of Role TechLead with the refusal text and the Card's line that names the package.
  # Prove: given a Card whose spec names a package and a recorded classifier refusal, when the hook reports it, then
  # the TechLead's to-do list holds one Wait that quotes the refusal and the Card's line; the same refusal twice for
  # one commit records one Wait.
  # Capacity: a Wait is a Stop of the stops table, which keeps its bound. Laws: none.
  @tag card: 222
  pending "A refusal that Conductor cannot lift becomes a Wait"
end
