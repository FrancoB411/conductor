---
name: card-writing-guide
description: Write or update Card bodies with a complete, bounded, consistent structure so any session can execute the Card from the body alone.
---

# Card Writing Guide

Write every Card body so another session or `Engineer` can execute the Card from the body alone, with no chat history required. Put all instructions in the Card body, never in comments.

Use Simplified Technical English, the project's ubiquitous language, and the Actor-and-Thing rule. Make an `Actor` (such as `Engineer`, `TechLead`, `Owner`, or the Actors of the project's ubiquitous language) perform every action. Do not let a `Thing` act on its own.

---

## Steps

1. **Pick the target repository.** Choose the most specific repository that owns the work.
2. **Run a real audit first.** Search code, scripts, configs, and existing Cards before you write the implementation plan. Record only results under `### Audit`.
3. **Write the Card body using the required sections.** Follow the section names that this template sets, which a project validator checks. Lead the title and opening section with the capability or removal gained. State outcomes in `### Story`, not implementation steps.
4. **Set required labels before readiness.** Set the labels the project requires before readiness.
5. **Check size and scope before handoff.** Keep the Card within size limits, split oversized work into separate Cards, and test only this Card's change.

---

## Size Limits and Splitting

- **Maximums per Card:** Keep each Card to at most 5 scenarios, at most 8 `Success Criteria` lines in total, and about 110 lines in the Card body.
- **Split rule:** Split work into separate Cards when a Card goes past a limit or bundles unrelated work.
- **Review rule:** When a review answer adds a new behavior, write a new Card for it. Do not add a paragraph to this Card.
- **Scope rule:** Write each scenario and each `Success Criteria` line so it tests only the change that this Card makes, and nothing else.

---

## Required Card Body Template

This template sets the section names, and a project validator checks them. Start a capability Card at `### Now We Can`, and do not repeat the Card title as a `#` or `##` heading. For a cleanup Card with no new user capability, start with `### What It Removes` (or state what the `Engineer` can do after the cleanup).

### Now We Can
1-3 sentences stating what the `Owner` or service can do once this ships. No implementation details.

### What It Removes
(Use instead of `### Now We Can` for a pure cleanup Card with no new user capability.) 1-3 sentences stating what code, config, or behavior this Card removes.

### Why It Matters
2-4 sentences explaining why this capability or removal matters now.

### Story
Write the Story in a gherkin code block.

```gherkin
Feature: [capability or removal name]
  As [Role]
  So that [state that stays true]
  I want [desired outcome]

  Scenario: [scenario name]
    Given [context]
    When [Actor performs action]
    Then [observable state]
```

### Runs Repeatedly
Write `Nothing runs repeatedly.`, or list `Job:`, `Bound:` (size after 1,000 runs or 30 days), and `Scenario:` for each loop, schedule, retry, or watcher.

### What It Is
1-2 sentences stating the concrete deliverable. Do not list file paths here.

### Audit
- **Gaps:** items not checked and why.
- **Changes the design:** changes to the plan from audit findings, or `None`.
- **Searched:** one line with exact commands or queries run (omit when it changes nothing in the plan).
- **Found:** one line with key findings (omit when it changes nothing in the plan).

### Success Criteria
**User-facing:**
- Given [context], when [Actor acts], then [observable result].

**Code/technical:**
- Given [context], when [Actor acts], then [observable result].

**Goals:**
- Given [context], when [Actor acts], then [observable result for a goal this Card moves]. (Omit `Goals:` when the Card moves no goal.)

### Implementation Plan
Group work by concern with exact file paths to create or edit. Put every file path here, not in `What It Is`.

### Out of Scope
- [Excluded item] -> [Card #N or new Card title]

### Open Questions
List only unresolved blockers.

### Closing Checklist
- [ ] CI passing
- [ ] `Success Criteria` met
- [ ] Preview or live link shared for review (omit when not applicable)
- [ ] Merged to `master` and branch deleted
- [ ] Worktree cleaned up (or reason noted for keeping it)
- [ ] `Owner` approved closing

---

## Rules

- Check `CI passing` before checking later items in `### Closing Checklist`.
- Never close a Card without `Owner` approval.
- Remove status labels when closing a Card.
- **Guide changes:** before a Card changes a guide, read the repo's guide rules (`guides/README.md`) and the `writing-style-guide` skill, and follow them. A guide helps a reader understand how the system works; a module's API goes in its docs. In `### Implementation Plan`, state the idea of the guide change in plain words, not its exact text.
