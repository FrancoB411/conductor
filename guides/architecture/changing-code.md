# Changing Code

## Purpose and Goals

> "We don't want test helpers in production code. this is basic software engineering." (the Owner, 2026-12-01)

The [decision log](../../docs/decisions/README.md) holds why each rule of this guide is as it is.

(checked by review: an option or an argument in `lib/` that only a test passes)

---

## How to Change Code

The steps of a code change are in [dendral/guides `changing-code.md`](https://git.dendral.net/dendral/guides/src/branch/master/changing-code.md). That guide also tells
when a change needs one pull request and when it needs two Cards. This guide contains the rules that apply only to
Conductor: the data and the callers that make a change need two Cards, and the checks that keep the code of Conductor
simple. In step 1, the audit compares the code with [Modules](modules.md) and [Boundary](boundary.md).

---

## How Conductor Keeps the Code Simple

The Owner reviews every pull request for its design. Three checks find code that makes the design harder to read, so the Owner does not have to find it by eye. `mix precommit` runs the three checks. CI runs them on each push.

### Copied Code

Credo's `DuplicatedCode` check finds a block of code that is the same in two places. A block counts when it has a mass of 20 or more. The mass is the number of nodes of code in the block. A copied 3-line function has a mass of about 21, so the check finds it. A copied one-line function has a mass of about 10, and the check does not find it. Copied code makes the design harder to read. The reader must compare the two copies, and a fix to one copy often misses the other. When the check finds a copy, the build fails and names both places. The Engineer moves the block into one function. Then both places call that function.

### A Module With Too Many Jobs

Credo's `ModuleDependencies` check counts the other modules that a module uses. The build fails when a module uses more than 10 other modules. Such a module usually does more than one job, and the reader must keep all those modules in mind at once. When the check fails, the build names the module and its number of dependencies. The Engineer finds the second job in the module and moves it into a new module. The check does not count the tests. It leaves out the 4 Phoenix modules that only connect the parts of the app: `lib/conductor/application.ex`, `lib/conductor_web.ex`, `lib/conductor_web/endpoint.ex` and `lib/conductor_web/components/core_components.ex`. Their job is to use many modules. It also leaves out, by one pattern, each module whose only job is to hold a list of modules: its file name ends in `_modules.ex`. Such a module has one job, however long its list is. For example, `Conductor.Core` lists what Core exports. So a new Command adds no exception to `.credo.exs` and no decision record.

### A Module Named for Its List

A module that does real work never takes a name that ends in `_modules.ex`, and the limit of 10 stays for it.

(checked by review: the check reads only the file name, so only a reader sees that a `_modules.ex` file does real work)

### Code That Nothing Calls

The `mix_unused` compiler finds a public function in `lib/` that no other code of `lib/` calls. Code that nothing calls makes the design harder to read, because the reader spends time on it and thinks that it has a job. When the compiler finds such a function, the build fails and names the function, its file and its line. The Engineer deletes the function. When only its own module calls it, the Engineer makes it private. When only the tests call it, the Engineer moves it to `test/support/`. An argument that only a test passes is code that nothing calls too: a setting that a test changes comes from the app's config.

The compiler runs in the `dev` compile of `mix precommit` and CI, which compiles `lib/` alone. So a call from a test or from `test/support/` never counts. The compiler does not see some calls: a call from outside `lib/`, such as an operator's `bin/conductor eval` or a supervisor's call of `start_link/1`, and a call that a framework makes by name, such as Phoenix, Ecto or LetMe. Each such function goes on the `unused` list of `mix.exs`, with its reason in a comment above it. A function with no reason fails the build.

Production code in `lib/` holds no test helpers: code that only tests call lives in `test/support/`. [dendral/guides `how-we-work.md`, section 2](https://git.dendral.net/dendral/guides/src/branch/master/how-we-work.md#2-code-that-explains-the-design) tells why.

---

## Each Change of the Core Comes With a Law

The decision core is the code that decides what happens to a Card: `Conductor.Core.CommandPicker`,
`Conductor.Core.Stops`, and the walk and the Checks of `Conductor.Core.Lifecycle`. `scripts/decision-core.txt` is the
one list of its paths. Changed-line coverage proves that a changed line ran, not that a rule holds for every Card
state. So a pull request that changes a file of the core adds or changes a law in `test/laws/`: a property test of the
rule that the change keeps, and a Lean proof through Lynx where Lynx translates the code. The step "A core change has
its law" of the job `laws` and `mix precommit` fail a pull request that changes a core file and no file of
`test/laws/`, and name each core file (kept by `test/features/conductor_474_test.exs` and
`test/conductor/core_change_has_law_test.exs`). When Lynx cannot translate a core change, the property law is still
required, and the pull request text names the code with no Lean proof (checked by review: the step cannot tell what Lynx
translates). The UI and the Adapters are not in the core: they keep changed-line coverage and their integration tests.

---

## The App and Its Build

Conductor is a Phoenix 1.8 app (`mix phx.new --database sqlite3`), made from the app template. It uses Tailwind v4
and daisyUI, Oban on SQLite, Credo, Boundary and Mimic. `mix phx.server` serves the app on port 4000. `mix precommit`
is the one list of checks: a new gate goes in it, and CI runs the same gate (checked by review: no test can tell a new
gate from another step of CI).

- **The start logic is Elixir.** To change how Conductor starts, edit `Conductor.Start`. Do not edit
  `scripts/start.sh`: it does only the bootstrap (the decision log, "The start command"). [Start Conductor](../start.md)
  gives the steps of a start.
- **The suite runs in partitions.** `mix precommit` and the job suite of CI run `mix test.partitions`: several
  `mix test` at the same time, each with its own BEAM and its own SQLite file. Both run the same 4 partitions, from one
  setting, with `--cover`. The task merges the coverage of all partitions into the one
  `cover/cobertura.xml` that the changed-line check reads (kept by `test/features/conductor_407_test.exs` and
  `test/conductor/partition_coverage_gate_test.exs`). `mix test` still runs the suite in one BEAM. The decision log, "How the suite runs", tells why.
- **`mix precommit` fails on a changed line that no test runs, as CI does.** The one script
  `scripts/changed-lines-covered.exs` holds the diff-cover command line, and both call it with their own base:
  `mix precommit` gives `origin/master`, and CI gives the master commit that its step "Code changed?" read. The devShell
  of `flake.nix` holds diff-cover ([conductor#415](https://git.dendral.net/dendral/conductor/issues/415)) (kept by
  `test/features/conductor_415_test.exs` and `test/conductor/changed_lines_gate_test.exs`).
- **The old test GitHost takes no new rule.** A pull request may delete lines of
  `test/support/adapters/git_host/fake.ex`, and may add none: a test of a new Gitea rule uses the stand-in of
  `test/support/adapters/git_host/gitea/`. CI and `mix precommit` run the same shell line. It fails on an added line
  ([conductor#607](https://git.dendral.net/dendral/conductor/issues/607); the decision log, "The old test
  GitHost") (kept by `.gitea/workflows/pr-qa.yml` and `mix.exs`).
- **The README is a page of the Docs.** `mix docs` builds the README, `AGENTS.md` and `guides/` into
  `priv/static/docs`, and the Docs open on the README (kept by `test/architecture/readme_in_docs_test.exs`).
- **Each Gitea link of a Markdown file opens on any device.** Each Gitea link in a tracked Markdown file starts with
  `https://git.dendral.net/`, never with `127.0.0.1:3000`, `localhost:3000` or `gitea:3000`, as
  [communication-style-guide.md](https://git.dendral.net/dendral/guides/src/branch/master/communication-style-guide.md#link-each-thing-you-name)
  asks ([conductor#557](https://git.dendral.net/dendral/conductor/issues/557)) (kept by
  `test/architecture/markdown_links_public_gitea_test.exs`).
- **The version of `master` is newer than the newest release.** After a release, set the version in `mix.exs` to the
  next release: the Docs and the MCP server show it (kept by
  `test/architecture/version_newer_than_release_test.exs`).
- **The public site is static.** `mix site.build` builds the public site, the landing page and the Docs, as static
  files. `site/Dockerfile` serves them with nginx.
- **The template names.** In the template repo, the Git host fills the repo name in the files that `.gitea/template`
  lists, and in the paths of those files (`lib/conductor/`). `scripts/check-template-names.sh` checks that list. CI
  runs this check only in the template repo.
- **The image migrates, then serves.** The start command of the `Dockerfile` must be
  `CMD ["/bin/sh", "-c", "/app/bin/migrate && exec /app/bin/server"]`. The pre-deployment command of a host such as
  Coolify runs in the old container, so it never makes the tables of the new code. An ENTRYPOINT script may migrate
  instead: `set -e`, then `/app/bin/migrate`, then `exec /app/bin/server`, or `exec "$@"` with a `CMD` that starts
  the server. `scripts/check-migrate-on-start.sh` fails PR QA when an app with migrations does neither.
- **Each CI job runs in the image that the Dockerfile defines.** The stage `ci` of the `Dockerfile` stands on the builder image of the release, so CI and prod run the same Elixir and Debian. It holds each tool that a job needs. The image job of PR QA and Code Scan builds it once in the runner's Docker, and gives its tag to the other jobs. A job installs no package at its start: add a tool to the stage `ci` ([conductor#589](https://git.dendral.net/dendral/conductor/issues/589)) (checked by review: an `apt-get` or an image tag in a workflow diff shows at once).

---

## When Conductor Needs Two Cards

A change needs two Cards, Expand and Contract, in two cases. In the first case, the new version must read data that
the old version saved. In the second case, a caller outside Conductor updates at a different time from the running
copy of Conductor. In Conductor, that data and those callers are:

- **Saved data:** saved Facts, marker comments, fingerprints, queued Commands, and a `Check` rule that judges open
  Cards.
- **Outside callers:** an Engineer session, and a `mix` task.

A migration only adds to the database (expand and contract). The standby migrates before its smoke test, while the
old copy still works on the database.
The old copy keeps working after a failed smoke test, and a RollBack starts the old code on the new schema. So a
migration adds only things that the old code does not need. A change that drops or renames a column or a table, or
changes a column's type, takes several Cards: add the new form, copy the data, switch the code to it, then drop the
old form. The Engineer and the reviewer check each new migration for this rule.

The Owner moves the Contract Card into Build when `ObanUniqueJob` and the StateKeeper hold no record in the old
format. The Expand Card
marks its compatibility code with a shortcut tag, in the form that
[Section 6 of Validation and Review](validation-and-review.md#6-shortcut-tags) gives. The TechLead lists that tag in
the `Fixes shortcuts:` line of the Contract Card. Conductor records `Pass` for `NoShortcuts` only after the Engineer
removes the tag from the repo.

(checked by review: a migration that removes, renames or changes the type of a column or a table)

---

## Applying Expand and Contract to New Checks

To add a new `Check` or to make a validation rule stricter, follow
[Expand and Contract for a New Check](https://git.dendral.net/dendral/guides/src/branch/master/changing-code.md#expand-and-contract-for-a-new-check).
In Conductor, the Expand Card makes the `Check` post a warning on the Card instead of recording `Fail`. When
Conductor records no warnings on open Cards, the Owner starts the Contract Card.

---

## Choosing the Check Tool at the Boundary

Pick the check tool that matches the scope of the rule:

- **Boundary definition (`boundary` file):** Guards calls between parts of Conductor. It answers whether one part may call another part at all (for example, blocking Commands from calling the StateKeeper).
- **Credo checks:** Guard rules finer than a module call—rules about one function or one code pattern inside a file that the `boundary` file cannot express (such as `OnlyClockUpdatesTime` for `StateKeeper.update_time/1` and the `Clock` Fact, `OnlyClockReadsTime` for runtime clock reads, and `NoNowOption` for `:now` options).

In one pull request, the Engineer adds the rule so that it fails at once. Then the compiler or Credo fails the build
on every crossing that is left. In the audit of step 1 of
[How to Change Code](https://git.dendral.net/dendral/guides/src/branch/master/changing-code.md#how-to-change-code), the TechLead lists every crossing
or pattern match of the rule.

When the change needs two Cards, both tools follow
[Expand and Contract for a New Check](https://git.dendral.net/dendral/guides/src/branch/master/changing-code.md#expand-and-contract-for-a-new-check).
In Credo, the Expand Card sets `exit_status: 0`, so the rule only warns. After the Contract Card, the rule stays in
the `boundary` file or in Credo, so a later crossing fails the build.

(checked by review: a rule about calls between modules in Credo, or a new rule that only warns in a single Card)
