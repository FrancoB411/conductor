defmodule Conductor.Features.Conductor207Test do
  # Pending stubs of card 207: the Owner gets each Delay alert as a message outside Gitea, sent through the
  # Activepieces Adapter. The Card turns each stub into a Cabbage test first, then builds until it passes
  # (conductor#138).
  use Conductor.PendingFeature, file: "conductor-207.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/207
  # Design: guides/architecture/modules.md#7-conductoradapters-libconductoradapters (line 110), the Activepieces
  # Adapter; the Delay rule of guides/architecture/card-lifecycle.md#4-fixes (line 233), "A Delay, not a count".
  # Build: lib/conductor/adapters/activepieces.ex with one notify/1 call (Req; the URL from config/runtime.exs and
  # .env.example), called by lib/conductor/commands/report_delay.ex after the label and the comment; a recorded answer
  # in test/cassettes/ with no URL and no token in it.
  # Prove: given a Stop of Cause ci-running past its Time budget, when the StateKeeper records the Delay, then the
  # Adapter posts one message that names the Card, the Cause and the start; run ReportDelay twice for the same Delay
  # and the Adapter posts once (fingerprint: the Delay). Contract test: the cassette and the Adapter agree.
  # Capacity: none. Laws: none.
  @tag card: 207
  pending "A Delay sends one message"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/207
  # Design: guides/architecture/ui-and-operations.md#2-displays-and-the-progress-page (line 29): the Delay label and
  # the one comment are the alert of today.
  # Build: the same Command: with no URL in the config, it keeps the label and the comment and logs one warning.
  # Prove: given no Activepieces URL in the settings, when a Delay is recorded, then the Card has the Delay label and
  # one comment, the Adapter is not called, and the log holds one warning (capture_log).
  # Capacity: none. Laws: none.
  @tag card: 207
  pending "No URL set sends nothing and fails nothing"
end
