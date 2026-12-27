# Capacity

## Purpose and Goals

> "What happens if this runs for a while? What contains the output?" (the Owner, 2026-10-27)

This guide explains how Conductor bounds every store that it writes to. A store is any location that keeps data between runs: a file, a folder, a database table, a queue, or a log. The module that owns each store declares its maximum size and its remover, so no store fills the host disk. It also explains how the Engineers and CI share the cores of the workstation ([The Engineers and CI Share the Cores](#the-engineers-and-ci-share-the-cores)). So no run starves the others. Last, it explains how CI keeps the long law cases for the night ([The Laws Run Fewer Cases on a Pull Request](#the-laws-run-fewer-cases-on-a-pull-request)).

This design moves two goals forward:

- **Reliability.** A full disk stops all work across Conductor, not just one Card. A bounded store with an active remover prevents disk exhaustion.
- **Legibility.** A reader finds the size limit and remover of every store in one place, right beside the store definition.

The [decision log](../../docs/decisions/README.md) holds why each rule of this guide is as it is.

(checked by review: a new store with no size limit or no remover)

---

### Why Every Store Needs a Bound

On Wed 2026-11-11, a full disk stopped Gitea and halted every active Card. A store with no bound and no remover had grown until the disk had no room left.

An unbounded store grows until it causes an unrelated failure, often at night, far from the code that wrote the data.

---

### The Rules

1. The module that owns each store states its maximum size after 1,000 Card runs.
2. The module that owns each store states its remover: what deletes or compresses old data, and when.
3. That module declares both limits beside the store. The StateKeeper owns every database table except Oban's jobs table ([Boundary](boundary.md#the-rules) rule 11).
4. For a store that grows with uptime rather than Card runs (such as a log), the module that owns it states its maximum size after 30 days.
5. Run logs keep at most 30 days of `info`-level entries, compressed, and never exceed 100 MB in total.

---

### How Conductor Keeps the Rules

The module that owns each store declares its size limit and remover in its moduledoc, as a `**Bound:**` paragraph and a `**Remover:**` paragraph. A script or a config file declares its store in its comments. The root step of the unit `conductor` states its bound in the comments of `scripts/setup-session-helper.sh`: at each start it writes at most four files and one group, and nothing when each part matches. When a pinned tool, such as Podman, is gone, it builds the tools again, each behind its one out-link (kept by `test/conductor/setup_session_helper_test.exs`). The unit file `priv/systemd/conductor-metrics.service` states the bound of the stored machine metrics: 30 days. The store test (`test/architecture/stores_declare_bounds_test.exs`) fails, and names the store, when one of these has no declaration: a table of the database, a module that writes a file, a script of `priv/` that sends output into a file, or a config file that gives Logger a file. A module that names a table declares it by its name.

A declaration may say that a store has no remover yet. The store test does not judge the words, so a person reads each "none yet" as a gap.

The TechLead writes a failing test whenever a table of storage differs from these rules, then an Engineer changes the table until the test passes.

---

### The Stores of Deploy

Deploy keeps at most nine files in `~/conductor`: a build log, a server log, an old server log and a smoke result for each copy, and `deploy-failed`. Each Deploy writes the build log and the smoke result of its copy new. The build log keeps the last 10 MB of the build output; then the server of the copy adds only the lines it writes before Logger starts and as it ends. Logger writes the server log, and moves it to the old server log, compressed, when it passes 10 MB. So the two server logs of a copy hold at most 20 MB, and the server logs of both copies at most 40 MB, after any uptime. The journal of systemd holds only the output of each start and stop of the unit `conductor`, and a crash before Logger starts. The unit sets no journal size, so journald's own limit bounds the unit's journal: `SystemMaxUse` of the system `journald.conf`, by default 10% of the file system and at most 4 GB. journald removes the oldest entries when the journal passes it.

---

### The Jobs Table

Oban keeps each Command as a job in its jobs table, `oban_jobs`, which `ObanUniqueJob` owns. A job stays while its Card is open, so the Card's start job keeps a second start out. After 1,000 Card runs the table has about 900 jobs, about 3 MB: the jobs of the open Cards, and the jobs of the last 30 days that name no Card, such as the redraw of the roadmap. Two removers keep it there. When a Card steps into Done, the StateKeeper deletes its jobs that ran. After each later Poller pass, it deletes the jobs that the Card's Done Commands left, until no job of the Card waits. While the Card's Engineer still runs, its jobs stay: the Stops read the done `stop_engineer` job from them ([conductor#545](https://git.dendral.net/dendral/conductor/issues/545)). Oban's Pruner deletes each job that ran more than 30 days ago.

---

### The Action Log

The StateKeeper keeps the Action log in the table `actions`: one entry for each run of a Command, at about 300 B. A Card run gives about 30 entries. The log of an open Card stays whole, so the Owner and the TechLead read every action on it. Once a day the StateKeeper deletes the log of each Card that is not open when its newest entry is 30 days old, and each entry of a key that is not a Card, such as the roadmap, when it is 30 days old. In the worst case 1,000 Cards close within 30 days: the table then holds about 30,000 rows, about 9 MB. The keys that are not Cards add about 750 rows in 30 days. The jobs table cannot hold the log: its remover deletes the jobs of a Card when the Card steps into Done.

---

### The Counts of the Refusals

The StateKeeper keeps the counts of the refusals in the table `refusals`: one row for each day, hook, rule and role, at under 200 B. About 40 rules, 2 roles and 56 days give at most 4,480 rows, under 1 MB, however many Cards run. The counts wait in memory for the next Clock Fact, one number for each hook, rule and role. Once a day the StateKeeper deletes the rows of each day older than 56 days (kept by `test/conductor/runtime/refusal_table_test.exs`).

---

### The Engineers and CI Share the Cores

On Sat 2026-12-12 six Engineers and the CI runner kept the workstation's 14 threads 95 to 99% busy, with over 200,000 context switches a second, and four pull requests waited 15 to 30 minutes each for CI. Each BEAM started one scheduler for each thread, and an idle scheduler busy-waits (spins) before it sleeps, so ten runtimes on 14 threads burned the CPU on spinning ([conductor#456](https://git.dendral.net/dendral/conductor/issues/456)). So each runtime takes a fixed share:

1. **Each Engineer's runtime takes its share.** Conductor puts ERL_FLAGS into the environment of each Engineer: `schedulers_per_runtime` schedulers (env `CONDUCTOR_ENGINEER_SCHEDULERS`, 4 when it is not set) and no busy-wait. A new value holds at the next start of Conductor (kept by `test/features/conductor_456_test.exs`).
2. **Each CI job takes its share.** Each workflow sets the same ERL_FLAGS with 3 schedulers, so the runner's 4 jobs at once use 12 of the 14 threads (kept by `test/architecture/ci_jobs_take_a_share_test.exs`). The Progress page shows how many of the 4 places are in use ([UI and Operations](ui-and-operations.md#the-section-capacity)) (kept by `test/features/conductor_732_test.exs`).
3. **Nothing runs in front of an Engineer's commands.** The limit is one environment variable: no wrapper, no shim and no queue (checked by review: no check can see a program that is not there; `test/features/conductor_227_test.exs` fails a new shell script and a shell script that sets ERL_FLAGS).

---

### The Laws Run Fewer Cases on a Pull Request

The job `laws` of PR QA took 12 to 19 minutes, the longest job of CI. Each law ran 500 to 2,000 cases on each push ([conductor#613](https://git.dendral.net/dendral/conductor/issues/613)). So CI splits the cases between the pull request and the night:

1. **Each law reads its case count from one function.** Each `check all` of `test/laws/` sets `max_runs: LawCases.max_runs(<full count>)` (kept by `test/architecture/law_case_count_test.exs`).
2. **A pull request and a push to master run at most 200 cases of each law, and the nightly run of master runs the full count.** PR QA also runs each night at 08:00 UTC on master. It writes its statuses on the newest commit of master. So a red nightly run marks master red. A red nightly run does not stop a Deploy or a merge with no second CI run: both read only the run of PR QA at the push to master. The change failure rate counts it for each merge since the nightly run before it (checked by review: the reviewer reads the `schedule` trigger and the `LAW_CASES` of the job `laws` in `.gitea/workflows/pr-qa.yml`).
3. **The job `law-mutants` runs the broken-copy tests, only when a pull request changes one of their inputs.** Each test that builds a broken copy of the Stops or the CommandPicker takes 60 to 160 seconds of Lean. Such a test carries the tag `law_mutants`. The job `laws` excludes the tag, and the job `law-mutants` runs it beside `laws`. Its step "Broken-copy inputs changed?" holds the one list of the inputs: the core, its laws, their support files and `lean-toolchain`. The list does not contain `mix.exs`, `mix.lock`, `flake.nix`, `flake.lock` and `pr-qa.yml`, which many Cards change ([conductor#629](https://git.dendral.net/dendral/conductor/issues/629)). With no changed input, the job skips its later steps and passes (kept by `test/features/conductor_629_test.exs`).
4. **The nightly run is the safety net of the broken copies.** It runs every broken-copy test, so it finds a dependency bump that breaks one within 24 hours (kept by `test/features/conductor_629_test.exs`).
5. **The nightly run takes the same share of the cores.** It runs the same jobs with the same ERL_FLAGS (kept by `test/architecture/ci_jobs_take_a_share_test.exs`).

---

### When You Bump Lean or Lynx

The job `law-mutants` does not run for a change of `mix.exs`, `mix.lock`, `flake.nix` or `flake.lock`. So the Engineer of a Lean or Lynx bump runs the broken-copy tests by hand before the push:

```sh
MIX_ENV=laws mix test --only law_mutants
```
