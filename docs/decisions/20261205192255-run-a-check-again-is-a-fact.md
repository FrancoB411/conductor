# A Request to Run a Check Again Is a Fact of the Card, Not an ObanUniqueJob Command

**Status:** accepted. The Engineer of
[card 204: The Owner or the TechLead runs any CheckStep of a Card again with one Command, and each TechLead session knows the Command](https://git.dendral.net/dendral/conductor/issues/204)
chose items 1 to 4, against the alternatives below. The Owner checks them at the pull request review.

## Context

The StateKeeper reuses the saved result of a Check while the fingerprint of the Facts that it reads stays the same
([0021](0021-fingerprinter.md)). ObanUniqueJob runs a fix Command once for each fingerprint. So when a Check keeps a
wrong result, for example after a model call of the code review timed out, the Card waits until an input changes.

The Card's plan names a new Command module in `lib/conductor/commands/` and a StateKeeper call that drops one saved
result. Two findings changed that plan:

- A module of `lib/conductor/commands/` is a Command that ObanUniqueJob runs on the OutsideWorld
  ([Boundary](../../guides/architecture/boundary.md#the-rules), rule 5). This request changes nothing outside
  Conductor. It changes only what the StateKeeper records, as the Owner's `grant` does.
- A drop of the saved result alone runs the Check again on the same Facts, so it gives the same result. The fix keeps
  its fingerprint, so ObanUniqueJob drops a second run of it. In the Card's scenario, the code review would not run
  again.

## Decision

1. **The request is a Fact of the Card.** The API takes `POST /api/commands/run_check_again` with the Card and the name
   of the Check. The Authorizer allows the Owner and the TechLead only. The StateKeeper records a `RunAgain` Fact with
   the time of the Clock, as the path "Owner, TechLead or Engineer → API → Command → StateKeeper" of
   [Signal Loop and State](../../guides/architecture/loop-and-state.md#2-the-one-way-signal-loop) says.
2. **The time joins the fingerprints.** The walk adds the time of the newest request to the fingerprint of the saved
   result of that Check, so the walk runs the Check again. When that Check stops the walk, the StateKeeper publishes a
   `CheckRanAgain` Event after the `CardChanged`. The Event holds the fix that the CommandPicker picks, with the time
   added to its fingerprint by the Fingerprinter, the one module that writes the suffix. The EventBus hands that fix to
   ObanUniqueJob, which runs it once more. The CommandPicker and `CardChanged` stay as
   they are: Lean proves the laws on the exact shape of `pick/2` and of the Event
   ([0023](0023-commandpicker-laws-with-lynx.md)), and a step in `pick/2` or a field in `CardChanged` broke each proof.
   A time, not a count, keys the request: the request lives in memory only, so a count would start at one again after
   a restart, and ObanUniqueJob would drop the fix as a repeat.
3. **The request stays out of the `card_states` row.** A RollBack starts the old code on that table, and the old code
   cannot read a key that it does not know (as for the `:code_review` Fact). A restart runs each Check again anyway.
4. **The TechLead's settings get a SessionStart hook.** Conductor does not start the TechLead's session, but it writes
   its settings at each start. The hook asks the API for the text of `priv/prompts/tech_lead/session_start.md`, with the
   name of each Check from the Check modules, so a new Check shows in the list with no edit of the prompt.

**Rejected:**

- **A Command module that ObanUniqueJob runs.** It would call the StateKeeper from a Command, which changes no
  OutsideWorld, and the reply could not say that the Check name or the Card is wrong.
- **A count of the requests.** A restart sets the count back, so the next request would not run the fix (item 2).
- **A drop of the saved result with no change of the fix's fingerprint.** The code review would not run again.

## Consequences

- A request runs the fix again only when its Check stops the walk. A request for a Check that passes runs the Check
  again and changes nothing else.
- The ReviewCode Command still writes no second review of a commit that has one. So a request runs the review again
  when the call failed and wrote no review, as in the Card's scenario, and not when a review comment exists.
- TellEngineer reads its commit from its fingerprint. When the job names the time of a request (`again`), it takes the
  suffix `:again-<time>` off. A job of the older form has no `again`, and runs as before.
- The TechLead has no way to send the Command yet: the tool policy refuses each command that reads a token file, until
  [card 107: Each Card's Engineer runs as its own Linux user, so no Engineer can read or forge another Card's token](https://git.dendral.net/dendral/conductor/issues/107)
  gives each Card its own Linux user. The Owner sends it from the Owner's terminal.
