# 0030: The Universal Guides Live in dendral/guides, and Conductor Links to Them

**Date:** Thu 2026-12-03

**Status:** accepted. The Owner created `dendral/guides` and set the model of the guides (conductor#55, comments
45492 and 45496). The TechLead answered the design questions while the Owner slept; the Owner checks them at the merge.

## Context

Each repo held its own copy of the reusable guides: the writing style guide, the card-writing guide and
`engineering-guidelines.md` in Conductor and the app template, and second copies of some rules in Dendral-Platform and
the vault. The copies drifted. A session in one repo never read a rule that lived only in another repo's copy: the
TechLead, which runs in Dendral-Platform, never read the rule "state the user intent first" (conductor#55, comment
45479).

The Owner's model: the guides tell an agent what it does, why, and how. Each of the three has four optional levels,
universal, stack, repo and task. Four questions sort a piece of information into one level: is it true for a repo with
another stack (universal), for every repo of this stack (stack), for this repo only (repo), or for this Card only
(task)?

## Decision

1. `dendral/guides` holds the universal guides: the communication style guide, the card-writing guide, how we work,
   changing code, testing as a practice, the decision log, the ubiquitous language and the four goals. Its README
   holds the what, why and how table and the four questions.
2. Conductor keeps no copy. It deletes `.claude/skills/writing-style-guide/`, `.claude/skills/card-writing-guide/` and
   `engineering-guidelines.md`. Its own guides keep only what is Conductor's own, and link to the universal guide for
   the rest. A test fails when a copy comes back.
3. The start hook (`scripts/guides-start.sh`) fetches `dendral/guides` into a local cache at each session start, and
   prints the communication style guide and the card-writing guide. When the fetch fails, it prints the last fetch.
   The full context of a session, at each start and clear, is conductor#81: the hook carries a shortcut tag for it.
4. AGENTS.md holds links only, in three tables: what, why and how, with one cell for each level. No agent edits
   AGENTS.md (comment 45387): the Engineer writes the new text in the pull request, and the Owner pastes it.
5. The boundary cases, sorted by the four questions:
   - The Card workflow (one Card, one pull request; a green, revertible pull request merges without the Owner) and
     the messaging rules are true on any stack: universal.
   - "A preview never touches production data" is universal. How a Phoenix app on Coolify does it (`*_ENABLED`, the
     seed script) is stack.
   - The test levels, the data states and the order of checks are universal. The tool for each level (Cabbage,
     `req_cassette`, Playwright) is stack, and goes to the testing guide of app-template#30.
   - The four goals take the names of the Owner's table: speed, reliability, legibility, reproducibility.
   - How one module works goes in the docs of that module, not in a guide. Example: how Conductor's Gitea twin works
     is in its `@moduledoc` only (card 63). The general rule it follows, a contract test replays a real answer, is in
     the universal testing guide.
   - Credo, `mix_unused` and the `boundary` file are stack tools. They stay in `guides/architecture/changing-code.md`
     until the app template's Card takes them; the limits and their records (ADR 0006, 0017, 0019) stay repo.
6. The shortcut tag: the universal part is in `how-we-work.md` (a tag names its ceiling and the Card of its upgrade
   path), and each repo's guide gives the exact form. Conductor's form, with its `[sc-...]` ID, stays in
   `guides/architecture/validation-and-review.md` section 6; a change to it changes the target design of
   `NoShortcuts` and needs the Owner. Today several tags in Conductor name no `<repo>#<n>` (for example `gitea.ex:246`, `start.ex:92`, `router.ex:11`).

## Alternatives

- **`dendral/app-template` as the shared repo.** The Owner chose it first, then created `dendral/guides`: the
  template is the stack level, and a repo on another stack (Dendral-Platform) must not read Phoenix guides.
- **A link in AGENTS.md only, with no fetch.** A link does not load the text into a session, so a session would start
  with no guides once the copies are gone.
- **A git submodule.** Each repo would pin an old commit of the guides, so a change would not reach the next session.

## Consequences

- A change to a universal guide is one pull request to `dendral/guides`. The next session that starts in Conductor
  reads it.
- A session that cannot reach Gitea reads the last fetch, or no guides at all on a new machine. The hook says which.
- The app template, Dendral-Platform and the vault still hold copies. Each removes them in its own Card.
- The Definition of Done change of comment 45499 is not in the card-writing guide yet: Dendral-Platform's
  `scripts/lint-card.sh` requires the section "Success Criteria (Definition of Done)", so the linter changes first.
