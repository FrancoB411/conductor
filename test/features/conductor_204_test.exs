defmodule Conductor.Features.Conductor204Test do
  # Pending stubs of card 204: the Owner or the TechLead runs any Check of a Card again with one Command, and each
  # TechLead session knows the Command. The Card turns each stub into a Cabbage test first, then builds until it
  # passes (conductor#138). The feature file says Check, the word of card 54, where the Card says the old word.
  use Conductor.PendingFeature, file: "conductor-204.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/204
  # Design: guides/architecture/card-lifecycle.md#run-a-check-at-will (line 265).
  # Build: lib/conductor/commands/rerun_check.ex through the API's Command route
  # (lib/conductor/inputs/api/command_route.ex), its name in core/command_names.ex, and a StateKeeper call that drops
  # one saved result by Card and Check and publishes CardChanged; the TechLead's start prompt (priv/prompts/tech_lead/)
  # lists the Checks it can run again, filled from the Check modules.
  # Prove: given a Card in Review with a saved CodeReviewPassed result, when the TechLead sends the Command, then the
  # saved result is gone and the next pass picks ReviewCode once more. An unknown Check name refuses with the list of
  # names and creates no atom.
  # Capacity: none. Laws: none.
  @tag card: 204
  pending "The TechLead runs the code review again"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/204
  # Design: guides/architecture/security-and-policy.md#2-authentication-and-authorization (line 21): the Authorizer
  # denies by default, and the policy names what each Role may call.
  # Build: the LetMe rule of lib/conductor/authorizer.ex for the new Command, for the Owner and the TechLead only.
  # Prove: given an Engineer's Account (its scope), when it sends the Command, then the Authorizer refuses it and the
  # API answers 403 with the rule's name.
  # Capacity: none. Laws: none.
  @tag card: 204
  pending "An Engineer may not run it"
end
