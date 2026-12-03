# Changing Code

## How to Change Code

The steps of every code change, and the rule of one pull request or two Cards, are universal: read
[dendral/guides `changing-code.md`](http://127.0.0.1:3000/dendral/guides/src/branch/master/changing-code.md). This guide holds what is Conductor's own: the data and
the callers that make a change need two Cards, and the checks that keep Conductor's code simple. The audit of step 1
compares the code with [Modules](modules.md) and [Boundary](boundary.md).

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

For test helpers in `lib/`, read [dendral/guides `how-we-work.md`, section 2](http://127.0.0.1:3000/dendral/guides/src/branch/master/how-we-work.md#2-code-that-explains-the-design) and [ADR 0016](../../docs/decisions/0016-no-test-helpers-in-lib.md).

---

## When Conductor Needs Two Cards

A change needs two Cards, Expand and Contract, when the new version must read data that the old version saved, or
when an outside caller updates apart from the running Conductor copy. In Conductor, that data and those callers are:

- **Saved data:** saved Facts, marker comments, fingerprints, queued Commands, and a `CheckStep` rule that judges open
  Cards.
- **Outside callers:** an Engineer session, and a `mix` task.

A migration only expands. The old copy keeps running on the database that a Deploy migrates. So a migration adds
only what the old code does not read ([ADR 0028](../../docs/decisions/0028-blue-green-deploy.md), item 11).

The Contract Card starts once `ObanUniqueJob` and the StateKeeper hold no record in the old format. The shortcut tag
of the Expand Card follows [Section 6 of Validation and Review](validation-and-review.md#6-shortcut-tags). The
TechLead lists the tag in the `Fixes shortcuts:` line of the Contract Card. Conductor records `Pass` for `NoShortcuts`
only when the Engineer removes the shortcut tag from the repo.

---

## Applying Expand and Contract to New CheckSteps

A new `CheckStep` or a stricter validation rule follows [Expand and Contract for a New Check](http://127.0.0.1:3000/dendral/guides/src/branch/master/changing-code.md#expand-and-contract-for-a-new-check).
In Conductor, the warning of Expand is a warning that the `CheckStep` posts on the Card instead of recording `Fail`.
The Owner starts the Contract Card once Conductor records zero warnings on open Cards.

---

## Choosing the Check Tool at the Boundary

Pick the check tool that matches the scope of the rule:

- **Boundary definition (`boundary` file):** Guards calls between parts of Conductor. It answers whether one part may call another part at all (for example, blocking Commands from calling the StateKeeper).
- **Credo checks:** Guard rules finer than a module call—rules about one function or one code pattern inside a file that the `boundary` file cannot express (such as `OnlyClockUpdatesTime` for `StateKeeper.update_time/1`, `OnlyClockReadsTime` for runtime clock reads, and `NoNowOption` for `:now` options).

In one pull request, the Engineer adds the rule as a failure at once, so the compiler or Credo fails the build on every remaining crossing. The TechLead lists every crossing or pattern match of the rule in the audit of step 1 of [How to Change Code](http://127.0.0.1:3000/dendral/guides/src/branch/master/changing-code.md#how-to-change-code).

When two Cards are required, both tools follow [Expand and Contract for a New Check](http://127.0.0.1:3000/dendral/guides/src/branch/master/changing-code.md#expand-and-contract-for-a-new-check).
The warning of Expand is `exit_status: 0` in Credo. The rule stays in the `boundary` file or Credo after the Contract
Card, so a new crossing fails the build later.
