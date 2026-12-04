# 0030: The Universal Guides Are in dendral/guides, and Conductor Links to Them

**Date:** Thu 2026-12-03

**Status:** accepted. The Owner created `dendral/guides` and set the model of the guides (conductor#55, comments
45492 and 45496). The TechLead answered the design questions while the Owner slept. The Owner checks them at the
merge.

## Context

Each repo had a copy of the reusable guides. Conductor and the app template each had the writing style guide,
the card-writing guide and `engineering-guidelines.md`. Dendral-Platform and the vault had second copies of some
rules. The copies became different over time. A session in one repo did not read a rule that was only in the copy of
another repo. For example, the TechLead runs in Dendral-Platform, so it never read the rule "state the user intent
first" (conductor#55, comment 45479).

The Owner's model: the guides tell an agent what it does, why it does it, and how. Each of the three has four levels,
and each level is optional: universal, stack, repo and task. Four questions put a piece of information in one level:

- Is it true for a repo with a different stack? Then it is universal.
- Is it true for every repo of this stack? Then it is stack.
- Is it true for this repo only? Then it is repo.
- Is it true for this Card only? Then it is task.

## Decision

1. `dendral/guides` holds the universal guides: the communication style guide, the card-writing guide, how we work,
   changing code, testing, the decision log, the ubiquitous language and the four goals. Its README holds the what,
   why and how table and the four questions.
2. Conductor has no copy of these guides. This change deletes `.claude/skills/writing-style-guide/`,
   `.claude/skills/card-writing-guide/` and `engineering-guidelines.md`. Conductor's guides hold only the rules that
   apply only to Conductor, and link to the universal guides for the rest. A test fails if a copy comes back.
3. At each session start, the start hook (`scripts/guides-start.sh`) fetches `dendral/guides` into a local cache. Then
   it prints the communication style guide and the card-writing guide. If the fetch fails, it prints the last fetch.
   conductor#81 gives a session its full context at each start and clear. The hook has a shortcut tag that names
   conductor#81.
4. AGENTS.md holds only links, in three tables: what, why and how. Each table has one row for each level. No agent
   edits AGENTS.md (comment 45387). For this Card, the Owner let the Engineer copy in the new text (comment 45935).
5. The boundary cases, sorted by the four questions:
   - The Card workflow is universal: one Card, one pull request, and a green pull request that can be reverted
     merges without the Owner. The messaging rules are universal too.
   - "A preview never touches production data" is universal. How a Phoenix app on Coolify does it (`*_ENABLED` and
     the seed script) is stack.
   - The test levels, the data states and the order of checks are universal. The tool for each level (Cabbage,
     `req_cassette`, Playwright) is stack. It goes in the testing guide of app-template#30.
   - The four goals use the names in the Owner's table: speed, reliability, legibility, reproducibility.
   - How one module works goes in the docs of that module, not in a guide. For example, only the `@moduledoc` of the
     Gitea twin of Conductor tells how it works (card 63). The general rule it follows is in the universal testing
     guide: a contract test replays a real answer.
   - Credo, `mix_unused` and the `boundary` file are stack tools. They stay in `guides/architecture/changing-code.md`
     until the Card of the app template moves them. The limits and their records (ADR 0006, 0017, 0019) are repo.
6. The shortcut tag: `how-we-work.md` holds the universal part. A tag names its limit and the Card that removes it.
   The guides of each repo give the exact form. The form for Conductor, with its `[sc-...]` ID, stays in
   `guides/architecture/validation-and-review.md` section 6. A change to that form changes the target design of
   `NoShortcuts`, so it needs the Owner. Today several tags in Conductor name no `<repo>#<n>` (for example
   `gitea.ex:246`, `start.ex:92`, `router.ex:11`).

## Alternatives

- **`dendral/app-template` as the shared repo.** The Owner chose it first, then created `dendral/guides`. The template
  is the stack level, and a repo on a different stack (Dendral-Platform) must not read Phoenix guides.
- **Only a link in AGENTS.md, with no fetch.** A link does not load the text into a session. When the copies are gone,
  a session would start with no guides.
- **A git submodule.** Each repo would stay on an old commit of the guides, so a change would not reach the next
  session.

## Consequences

- To change a universal guide, open one pull request on `dendral/guides`. The next session that starts in Conductor
  reads the change.
- If a session cannot reach Gitea, it reads the last fetch. On a new machine, it has no guides. The hook says which
  case it is.
- The app template, Dendral-Platform and the vault still have copies. A separate Card removes the copies in each of
  them.
- The card-writing guide does not have the Definition of Done change of comment 45499 yet. The script
  `scripts/lint-card.sh` of Dendral-Platform requires the section "Success Criteria (Definition of Done)", so the linter must change
  first.
