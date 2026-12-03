# Changing Code

## How to Change Code

Follow these steps in order whenever you change code:

1. **Audit callers, Boundaries, and code patterns.** The TechLead maps every caller, module, file, line number, Boundary crossing, and code pattern that the change touches. The TechLead compares current code against [Modules](modules.md) and [Boundary](boundary.md). When current code contradicts the target design, the target design is the goal.
2. **Design the code you want.** The Engineer writes down the target design for the change before editing code. The design follows [Modules](modules.md), the Actor-and-Thing rule, and the Ubiquitous Language.
3. **Refactor to make the change easy.** The Engineer prepares existing modules and interfaces so the new behavior fits cleanly without mixing unrelated changes.
4. **Expand and contract.** The Engineer changes code in one pull request for self-contained code changes, or splits work into two Cards when compatibility across a Deploy or an external caller requires it.
5. **Update guides in the same PR.** The TechLead lists each guide line to change in the Card's docs update section while the Card is in `Draft`. The Engineer updates those lines in the same pull request as the code so `master` stays consistent, reviewers check exact lines rather than guessing, and repeated rules across guides stand out.

---

## How Conductor Keeps the Code Simple

The Owner reviews every pull request for its design. Three checks find code that makes the design harder to read, so the Owner does not have to find it by eye. `mix precommit` runs the three checks. CI runs them on each push. The [decision record](../../docs/decisions/0006-code-simple-checks.md) tells why each check works as it does. [ADR 0017](../../docs/decisions/0017-copied-code-mass-20.md) tells why the limit of the copied code check is 20.

### Copied Code

Credo's `DuplicatedCode` check finds a block of code that is the same in two places. A block counts when it has a mass of 20 or more. The mass is the number of nodes of code in the block. A copied 3-line function has a mass of about 21, so the check finds it. A copied one-line function has a mass of about 10, and the check does not find it. Copied code makes the design harder to read. The reader must compare the two copies, and a fix to one copy often misses the other. When the check finds a copy, the build fails and names both places. The Engineer moves the block into one function. Then both places call that function.

### A Module With Too Many Jobs

Credo's `ModuleDependencies` check counts the other modules that a module uses. The build fails when a module uses more than 10 other modules. Such a module usually does more than one job, and the reader must keep all those modules in mind at once. When the check fails, the build names the module and its number of dependencies. The Engineer finds the second job in the module and moves it into a new module. The check does not count the tests. It also leaves out 5 modules that only connect the parts of the app: `lib/conductor/application.ex`, `lib/conductor_web.ex`, `lib/conductor_web/endpoint.ex`, `lib/conductor_web/components/core_components.ex` and `lib/conductor/commands.ex`. Phoenix writes most of these modules, and their job is to use many modules. `lib/conductor/commands.ex` only lists the Commands ([ADR 0024](../../docs/decisions/0024-two-owner-approvals.md)).

### Code That Nothing Calls

The `mix_unused` compiler finds a public function in `lib/` that no other code of `lib/` calls. Code that nothing calls makes the design harder to read, because the reader spends time on it and thinks that it has a job. When the compiler finds such a function, the build fails and names the function, its file and its line. The Engineer deletes the function. When only its own module calls it, the Engineer makes it private. When only the tests call it, the Engineer moves it to `test/support/`. An argument that only a test passes is code that nothing calls too: a setting that a test changes comes from the app's config.

The compiler runs in the `dev` compile of `mix precommit` and CI, which compiles `lib/` alone. So a call from a test or from `test/support/` never counts. The compiler does not see some calls: a call from outside `lib/`, such as an operator's `bin/conductor eval` or a supervisor's call of `start_link/1`, and a call that a framework makes by name, such as Phoenix, Ecto or LetMe. Each such function goes on the `unused` list of `mix.exs`, with its reason in a comment above it. A function with no reason fails the build. The [decision record](../../docs/decisions/0019-unused-code-fails-the-build.md) tells why the check works as it does.

For test helpers in `lib/`, read [engineering-guidelines.md](../../engineering-guidelines.md), section 1, and [ADR 0016](../../docs/decisions/0016-no-test-helpers-in-lib.md).

---

## When to Use Two Cards vs. One PR

Test whether a change needs two Cards before splitting work:

- **Use two Cards only when needed.** Split a change into two Cards only when the new version must read data that the old version saved (such as saved Facts, marker comments, fingerprints, queued Commands, or a `CheckStep` rule that judges open Cards), or when an external caller (such as an Engineer session or a `mix` task) updates outside the running Conductor copy.
- **Use one PR for everything else.** For code-only changes, run expand, move, and contract commits in one pull request. The compiler checks every caller in one build, and one revert undoes the full change.
- **Avoid extra two-Card cost.** Each extra Card repeats validation, design review, the Owner's move into Build, CI, and code review, and the second Card waits on the first.
- **A migration only expands.** The old copy keeps running on the database that a Deploy migrates. So a migration adds only what the old code does not read ([ADR 0028](../../docs/decisions/0028-blue-green-deploy.md), item 11).

When two Cards are required:

1. **Expand (First Card).** The Engineer adds the new schema, interface, or format and keeps support for the old one. Conductor writes new data in the new format while reading existing data in the old format. For an external caller, the Engineer keeps the old interface until external callers move. The Engineer marks temporary compatibility code with a **shortcut tag** ([Section 6 of Validation and Review](validation-and-review.md#6-shortcut-tags)) whose upgrade path names the Contract Card.
2. **Contract (Second Card).** Once `ObanUniqueJob` and the StateKeeper hold no records in the old format and external callers use the new interface, the Engineer deletes the compatibility code and removes the shortcut tag. The TechLead lists the tag in the `Fixes shortcuts:` line of the Contract Card. Conductor records `Pass` for `NoShortcuts` only when the Engineer removes the shortcut tag from the repo. The Owner starts the Contract Card only after old records clear.

---

## Applying Expand and Contract to New CheckSteps

Engineers apply this same pattern when they add a new `CheckStep` or tighten a validation rule:

1. **Expand.** The Engineer adds the new rule so Conductor evaluates it and posts a warning instead of recording `Fail`. Open Cards continue moving while the TechLead updates them to meet the new rule.
2. **Contract.** Once Conductor records zero warnings on open Cards, the Owner starts the Contract Card. The Engineer updates the `CheckStep` so Conductor records `Fail` when a Card does not meet the rule.

---

## Choosing the Check Tool at the Boundary

Pick the check tool that matches the scope of the rule:

- **Boundary definition (`boundary` file):** Guards calls between parts of Conductor. It answers whether one part may call another part at all (for example, blocking Commands from calling the StateKeeper).
- **Credo checks:** Guard rules finer than a module call—rules about one function or one code pattern inside a file that the `boundary` file cannot express (such as `OnlyClockUpdatesTime` for `StateKeeper.update_time/1`, `OnlyClockReadsTime` for runtime clock reads, and `NoNowOption` for `:now` options).

In one pull request, the Engineer adds the rule as a failure at once, so the compiler or Credo fails the build on every remaining crossing. The TechLead lists every crossing or pattern match of the rule in the audit of step 1 of [How to Change Code](#how-to-change-code).

When two Cards are required, both tools follow the same two-step pattern: **Expand adds the rule as a warning (`exit_status: 0` in Credo); Contract makes it fail.**

1. **Expand (First Card).** The Engineer adds the new path and adds the rule to the `boundary` file or Credo as a warning (`exit_status: 0` in Credo) so the build warns on remaining crossings.
2. **Contract (Second Card).** The Engineer updates callers to the new path, verifies tests, deletes the old path, and switches the `boundary` rule or Credo check to fail the build. Because the rule stays in the `boundary` file or Credo check after cleanup, new crossings fail the build later.
