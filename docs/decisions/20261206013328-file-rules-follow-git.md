# An Engineer's File Rules Follow Git and Its Card, and a New Session Gets the Live Grants

**Status:** accepted. The Owner approved the git rule in
[card 126: The tool policy closes the gaps of its first build](https://git.dendral.net/dendral/conductor/issues/126)
("Wouldn't it make sense to just no let it change files that aren't in version control?", then "yes" to the
combined design, Sat 2026-12-05). The TechLead amended the Card for item 2 on the Engineer's question, Sat 2026-12-05.
The Engineer of card 126 chose items 5 to 7, against the alternatives below. The Owner checks them at the pull request
review.

## Context

A deny rule of the settings named `AGENTS.md`, and the only deliverable of a Card was a change to `AGENTS.md`: the
Card stopped for 210 minutes ([Concept-Garden#37](https://git.dendral.net/dendral/Concept-Garden/issues/37#issuecomment-46665)).
A list of names cannot know which file a Card may change. ADR 0034 also left four gaps: a new session lifted no rule
of a live grant, the rule for the label Irreversible refused every label removal on such a Card, the API read the
Clock, and the Authorizer keyed each LetMe rule by its action on a guess.

## Decision

1. **An edit follows git.** An Engineer may edit a file of its Card's clone that git tracks, or a new file that git
   does not ignore. An edit outside the clone, or of a file that git ignores, is refused. No grant lifts it.
2. **A read is refused only for a secret file**: `.envrc`, `.env` and the token folder. Other reads stay allowed. The
   alternative, the git rule for reads too, would refuse `deps/`, `_build/` and the guides cache, which an Engineer
   reads at each Card; the Owner's words were about change.
3. **A locked file follows the Card.** An edit of a locked file is refused unless the Card's `### Implementation Plan`
   names it. A production command (`terraform` or `tofu` `apply` or `destroy`) is always refused.
4. **Each session start writes the settings again.** The SessionStart hook of each session hands the write, with the
   rules that the live grants of its Account lift and the locked files of its Card. Until it lands, the settings lift
   no rule: the safe side.
5. **The file facts come from the machine at each call.** The API resolves the path against the clone, with each
   link followed, and asks `git check-ignore`. The alternative, a list of ignored files kept in a Fact, would go stale
   at each change of `.gitignore`.
6. **The API reads the time of the last `Clock` Fact from the StateKeeper**, and the start sends the first one before
   the work that asks. This replaces item 7 of [0034](0034-tool-policy-build.md). A Credo check keeps `Clock.now/0` out
   of the API. The alternative, a time of `nil` before the first Fact with a 503 at each route, would make each caller
   handle a case that the start can prevent.
7. **The Card Fact keeps the id of each label**, and the rule for the label Irreversible refuses only a call that takes
   off one of its ids. A Card whose ids the StateKeeper does not know yet gets the old answer: each removal is refused.

## Consequences

- An approved deliverable no longer stops a Card, and no rule opens a secret file.
- With a broken hook, the settings cannot name each file that git ignores, so a shell command can read one in the
  Card's own clone. The Card's own Linux user (conductor#107) cannot read the files of Conductor's Linux user, so no
  secret of Conductor is open to it.
- Each file call of an Engineer runs `realpath` and `git` as the Engineer's Linux user, through `sudo`, in the API.
