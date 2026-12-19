defmodule Conductor.Features.Conductor78Test do
  # Pending stubs of card 78: communication in Conductor follows the communication style guide. No design yet: the
  # TechLead lists the options for each failure of the Owner's list, and the Owner picks. The Card turns each stub
  # into a Cabbage test first, then builds until it passes (conductor#138).
  use Conductor.PendingFeature, file: "conductor-78.feature"

  # Card: https://git.dendral.net/dendral/conductor/issues/78
  # Design: guides/architecture/tool-policy.md#2-the-adapter (line 56): the Adapter writes each session's settings and
  # hooks, where a reply hook would live; the rules are the shared communication style guide of dendral/guides. The
  # mechanism is the Owner's pick (the Card, "Candidate, not chosen").
  # Build: the option the Owner picks for the TechLead's replies, such as a Stop hook that checks the form of a reply
  # (one topic, "card <n>: <Title>", the terms of guides/ubiquitous-language.md), written by the Adapter.
  # Prove: given a recorded TechLead reply, when the check runs, then it passes a reply that keeps one topic, names
  # each Card by number and title and uses the terms, and names the rule that a bad reply breaks.
  # Capacity: none. Laws: none.
  @tag card: 78
  pending "The TechLead's reply follows the guide"

  # Card: https://git.dendral.net/dendral/conductor/issues/78
  # Design: guides/architecture/card-lifecycle.md#5-append-only-marker-comments-and-board-sync (line 281): the
  # Conductor writes its records as append-only comments on the Card; card 59 records each action and its reason.
  # Build: each Command that moves a Card or changes it writes one comment in plain words that says what Conductor did
  # and why (the record of card 59), with readability first.
  # Prove: given a Card that Conductor moves (the test GitHost), when the Owner reads the Card, then its newest comment
  # says what Conductor did and why, in one sentence of plain words with an Actor.
  # Capacity: none (one comment for each move). Laws: none.
  @tag card: 78
  pending "Conductor records why it acts"

  # Card: https://git.dendral.net/dendral/conductor/issues/78
  # Design: guides/architecture/modules.md#9-conductorprompts-libconductorpromptsex-files-in-privprompts (line 130),
  # "Prompts point to AGENTS.md": the prompt tells the Engineer to read AGENTS.md for how to work and how to write.
  # Build: priv/prompts/engineer/first.md tells the Engineer to follow the design guides of guides/architecture/ and the
  # communication style guide, through AGENTS.md; the test fills the prompt with Conductor.Prompts.
  # Prove: given a Card in Build, when Conductor starts the Engineer (the test Engineer records the first prompt), then
  # the prompt names AGENTS.md, the design guides and the communication style guide.
  # Capacity: none. Laws: none.
  @tag card: 78
  pending "The Engineer's first prompt names the guides"
end
