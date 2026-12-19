defmodule Conductor.Features.Conductor208Test do
  # Pending stubs of card 208: Conductor reads and starts the Deploy of a Card's app through a Coolify Adapter, so a
  # merged Card shows whether its app went live. A Draft: the Owner first confirms the job of the Adapter (the Card's
  # Open Questions), and the TechLead writes the plan. The Card turns each stub into a Cabbage test first
  # (conductor#138).
  use Conductor.PendingFeature, file: "conductor-208.feature"

  # Card: https://git.dendral.net/dendral/conductor/issues/208
  # Design: guides/architecture/modules.md#7-conductoradapters-libconductoradapters (line 109), the Coolify Adapter;
  # guides/architecture/boundary.md#the-rules (line 32), rules 4 and 5: a Sensor reads through an Adapter.
  # Build: lib/conductor/adapters/coolify/ (Req on /api/v1/deployments and /api/v1/applications/{uuid}), a Sensor read
  # of the Deploy of the Card's app after its merge, and one comment Command with the Deploy and its result.
  # Prove: given a Card of a repo that Coolify deploys (recorded Coolify answers), when its pull request merges and the
  # Deploy finishes, then the Card gets one comment that names the Deploy and its result. Contract test: the Coolify
  # twin and a recorded answer agree.
  # Capacity: none. Laws: none.
  @tag card: 208
  pending "The Deploy after a merge succeeds"

  # Card: https://git.dendral.net/dendral/conductor/issues/208
  # Design: guides/ubiquitous-language.md#stops (line 116): a Stop has a Cause; the Card adds a Cause for a failed
  # Deploy.
  # Build: the Sensor Fact of a failed Deploy becomes a Stop of the Card with a Cause that names the Deploy, in the
  # StateKeeper (lib/conductor/core/stops.ex and the stops table).
  # Prove: given the same Card, when the Deploy fails (a recorded answer), then the Card has one open Stop whose Cause
  # names the Deploy, and the Owner sees it on the to-do list when it passes its Time budget.
  # Capacity: the stops table keeps its bound. Laws: none.
  @tag card: 208
  pending "A failed Deploy is a Stop"
end
