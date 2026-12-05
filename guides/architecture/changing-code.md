# Changing Code

## How to Change Code

The steps of a code change are in [dendral/guides `changing-code.md`](http://127.0.0.1:3000/dendral/guides/src/branch/master/changing-code.md). That guide also tells
when a change needs one pull request and when it needs two Cards. This guide holds the rules that apply only to
Conductor: the data and the callers that make a change need two Cards, and the checks that keep the code of Conductor
simple. In step 1, the audit compares the code with [Modules](modules.md) and [Boundary](boundary.md).

---

## How Conductor Keeps the Code Simple

The Owner reviews every pull request for its design. Three checks find code that makes the design harder to read, so the Owner does not have to find it by eye. `mix precommit` runs the three checks. CI runs them on each push. The [decision record](../../docs/decisions/0006-code-simple-checks.md) tells why each check works as it does. [ADR 0017](../../docs/decisions/0017-copied-code-mass-20.md) tells why the limit of the copied code check is 20.

### Copied Code

Credo's `DuplicatedCode` check finds a block of code that is the same in two places. A block counts when it has a mass of 20 or more. The mass is the number of nodes of code in the block. A copied 3-line function has a mass of about 21, so the check finds it. A copied one-line function has a mass of about 10, and the check does not find it. Copied code makes the design harder to read. The reader must compare the two copies, and a fix to one copy often misses the other. When the check finds a copy, the build fails and names both places. The Engineer moves the block into one function. Then both places call that function.

### A Module With Too Many Jobs

Credo's `ModuleDependencies` check counts the other modules that a module uses. The build fails when a module uses more than 10 other modules. Such a module usually does more than one job, and the reader must keep all those modules in mind at once. When the check fails, the build names the module and its number of dependencies. The Engineer finds the second job in the module and moves it into a new module. The check does not count the tests. It leaves out the 4 Phoenix modules that only connect the parts of the app: `lib/conductor/application.ex`, `lib/conductor_web.ex`, `lib/conductor_web/endpoint.ex` and `lib/conductor_web/components/core_components.ex`. Their job is to use many modules. It also leaves out, by one pattern, each module whose only job is to hold a list of modules: its file name ends in `_modules.ex`. Such a module has one job, however long its list gets. For example, `Conductor.Commands` lists each Command, and `Conductor.Core` lists what Core exports. So a new Command adds no exception to `.credo.exs` and no decision record. A module that does real work never takes a name that ends in `_modules.ex`, and the limit of 10 stays for it ([the decision](../../docs/decisions/20261205042011-list-modules-by-one-pattern.md)).

### Code That Nothing Calls

The `mix_unused` compiler finds a public function in `lib/` that no other code of `lib/` calls. Code that nothing calls makes the design harder to read, because the reader spends time on it and thinks that it has a job. When the compiler finds such a function, the build fails and names the function, its file and its line. The Engineer deletes the function. When only its own module calls it, the Engineer makes it private. When only the tests call it, the Engineer moves it to `test/support/`. An argument that only a test passes is code that nothing calls too: a setting that a test changes comes from the app's config.

The compiler runs in the `dev` compile of `mix precommit` and CI, which compiles `lib/` alone. So a call from a test or from `test/support/` never counts. The compiler does not see some calls: a call from outside `lib/`, such as an operator's `bin/conductor eval` or a supervisor's call of `start_link/1`, and a call that a framework makes by name, such as Phoenix, Ecto or LetMe. Each such function goes on the `unused` list of `mix.exs`, with its reason in a comment above it. A function with no reason fails the build. The [decision record](../../docs/decisions/0019-unused-code-fails-the-build.md) tells why the check works as it does.

For test helpers in `lib/`, read [dendral/guides `how-we-work.md`, section 2](http://127.0.0.1:3000/dendral/guides/src/branch/master/how-we-work.md#2-code-that-explains-the-design) and [ADR 0016](../../docs/decisions/0016-no-test-helpers-in-lib.md).

---

## No New Shell Script

Conductor is a Phoenix app, so each new step is Elixir. Shell scripts are hard to test and to change, and they grow in number. The build fails on a shell script that is not on the allowed list, [`config/shell-scripts.allowed`](../../config/shell-scripts.allowed). A shell script is a `.sh` file, or a file whose first line is the shebang of a shell. The failure names each such script and the list. The Engineer rewrites the step in Elixir. When a step cannot be Elixir, for example a bootstrap that runs before Elixir is on the machine, the Owner adds the script to the list with its reason. The list holds one line for each script, with its reason after a `#`. A line with no reason fails the build, and so does a line whose script is gone. The [decision record](../../docs/decisions/20261205053910-shell-scripts-on-an-allowed-list.md) tells why the check works as it does.

---

## When Conductor Needs Two Cards

A change needs two Cards, Expand and Contract, in two cases. In the first case, the new version must read data that
the old version saved. In the second case, a caller outside Conductor updates at a different time from the running
copy of Conductor. In Conductor, that data and those callers are:

- **Saved data:** saved Facts, marker comments, fingerprints, queued Commands, and a `CheckStep` rule that judges open
  Cards.
- **Outside callers:** an Engineer session, and a `mix` task.

A migration only adds to the database (expand and contract). The standby migrates before its smoke test, while the
old copy still works on the database ([the decision](../../docs/decisions/20261204221606-conductor-runs-as-a-prod-release.md)).
The old copy keeps working after a failed smoke test, and a RollBack starts the old code on the new schema. So a
migration adds only things that the old code does not need. A change that drops or renames a column or a table, or
changes a column's type, takes several Cards: add the new form, copy the data, switch the code to it, then drop the
old form. The Engineer and the reviewer check each new migration for this rule.

The Contract Card starts when `ObanUniqueJob` and the StateKeeper hold no record in the old format. The Expand Card
marks its compatibility code with a shortcut tag, in the form that
[Section 6 of Validation and Review](validation-and-review.md#6-shortcut-tags) gives. The TechLead lists that tag in
the `Fixes shortcuts:` line of the Contract Card. Conductor records `Pass` for `NoShortcuts` only after the Engineer
removes the tag from the repo.

---

## Applying Expand and Contract to New CheckSteps

To add a new `CheckStep` or to make a validation rule stricter, follow
[Expand and Contract for a New Check](http://127.0.0.1:3000/dendral/guides/src/branch/master/changing-code.md#expand-and-contract-for-a-new-check).
In Conductor, the Expand Card makes the `CheckStep` post a warning on the Card instead of recording `Fail`. When
Conductor records no warnings on open Cards, the Owner starts the Contract Card.

---

## Choosing the Check Tool at the Boundary

Pick the check tool that matches the scope of the rule:

- **Boundary definition (`boundary` file):** Guards calls between parts of Conductor. It answers whether one part may call another part at all (for example, blocking Commands from calling the StateKeeper).
- **Credo checks:** Guard rules finer than a module call—rules about one function or one code pattern inside a file that the `boundary` file cannot express (such as `OnlyClockUpdatesTime` for `StateKeeper.update_time/1`, `OnlyClockReadsTime` for runtime clock reads, and `NoNowOption` for `:now` options).

In one pull request, the Engineer adds the rule so that it fails at once. Then the compiler or Credo fails the build
on every crossing that is left. In the audit of step 1 of
[How to Change Code](http://127.0.0.1:3000/dendral/guides/src/branch/master/changing-code.md#how-to-change-code), the TechLead lists every crossing
or pattern match of the rule.

When the change needs two Cards, both tools follow
[Expand and Contract for a New Check](http://127.0.0.1:3000/dendral/guides/src/branch/master/changing-code.md#expand-and-contract-for-a-new-check).
In Credo, the Expand Card sets `exit_status: 0`, so the rule only warns. After the Contract Card, the rule stays in
the `boundary` file or in Credo, so a later crossing fails the build.
