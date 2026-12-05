defmodule Conductor.Features.Conductor199Test do
  # Pending stubs of card 199: Conductor validates a Card's spec before its Engineer starts, so no Engineer builds from
  # a Card with a missing section or a broken Story (SpecValid). The Card turns each stub into a Cabbage test first,
  # then builds until it passes (conductor#138).
  use Conductor.PendingFeature, file: "conductor-199.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/199
  # Design: guides/architecture/validation-and-review.md#2-card-validation (line 19), "Syntactic validation" and "How
  # Conductor Uses Validation Results"; the SpecValid row of guides/architecture/card-lifecycle.md#drafttobuild (line 154).
  # Build: lib/conductor/core/card_spec.ex (pure: the required sections of the card-writing guide and the Gherkin
  # parser of the feature tests), lib/conductor/core/lifecycle/checks/spec_valid.ex in transitions/draft_to_build.ex
  # after MovedIntoBuild, and the to-do Query (lib/conductor/inputs/api/queries/to_do.ex) for the failed rule.
  # Prove: given a Card in Draft whose Story has a Scenario with no Then step, when the Owner moves it into Build (the
  # Board Sensor of the test GitHost), then the Walk stops at SpecValid, no StartEngineer is picked, and the TechLead's
  # to-do list names the Card and the rule. A property test over Card bodies: each required section missing in turn
  # gives Fail and names the section.
  # Capacity: none (the result is a marker comment with its fingerprint). Laws: none.
  @tag card: 199
  pending "A Card with a broken Story stays in Draft"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/199
  # Design: guides/architecture/validation-and-review.md#2-card-validation (line 24), "Semantic validation", and
  # guides/architecture/validation-and-review.md#3-fingerprints-and-saved-results (line 37).
  # Build: a Check that waits on outside work, like the code review (lib/conductor/adapters/reviewer.ex, a prompt in
  # priv/prompts/), with its marker comment and its MarkerReader read; the Card's Open Questions say the Owner may
  # make it a second Card.
  # Prove: given a Card that passes the syntactic rules and holds two statements that contradict (a recorded model
  # answer), when Conductor validates it, then one comment for the TechLead holds the finding and the Walk goes on.
  # Run the Walk twice on the same spec, model and module: the model is called once.
  # Capacity: none. Laws: none.
  @tag card: 199
  pending "A semantic finding warns and does not stop"
end
