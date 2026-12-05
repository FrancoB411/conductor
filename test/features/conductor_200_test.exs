defmodule Conductor.Features.Conductor200Test do
  # Pending stubs of card 200: the TechLead gets a design review of a Card before Build, with each finding tagged
  # blocking or advice and by its origin. The Card turns each stub into a Cabbage test first, then builds until it
  # passes (conductor#138). The Owner first decides whether the section stays in Conductor (the Card's Open Questions).
  use Conductor.PendingFeature, file: "conductor-200.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/200
  # Design: guides/architecture/validation-and-review.md#4-design-review (line 51), "How reviewers tag each finding".
  # Build: lib/conductor/commands/review_design.ex (one bounded call through lib/conductor/adapters/reviewer.ex, as
  # ReviewCode), lib/conductor/core/design_review.ex (the two tags and the pass rule, reusing core/code_review/),
  # priv/prompts/reviewer/design.md, the name in core/command_names.ex and an API Command route for the TechLead Role.
  # Prove: given a Draft Card whose plan misses a caller of a changed function (a recorded model answer), when the
  # TechLead sends the Command, then one comment holds a finding tagged blocking and completeness, and the review
  # does not pass. A finding with no citation is dropped (the citation check of the code review).
  # Capacity: none (one marker comment for each review). Laws: none.
  @tag card: 200
  pending "A review with a blocking finding"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/200
  # Design: guides/architecture/validation-and-review.md#4-design-review (line 61), "How to answer a review", step 2.
  # Build: the same Command: its fingerprint is the Card text, so a decisions comment changes no input.
  # Prove: given a Card with a review, when the TechLead posts a decisions comment and asks again on the same text,
  # then the model runs once and Conductor posts no second review.
  # Capacity: none. Laws: none.
  @tag card: 200
  pending "A decisions comment starts no review"
end
