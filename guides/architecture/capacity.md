# Capacity

## Purpose and Goals

> "What happens if this runs for a while? What contains the output?" (the Owner, 2026-10-27)

This guide explains how Conductor bounds every store that it writes to. A store is any location that keeps data between runs: a file, a folder, a database table, a queue, or a log. The module that owns each store declares its maximum size and its remover, so no store fills the host disk. It also explains how the Engineers and CI share the cores of the workstation, so no run starves the others ([The Engineers Share the Cores](#the-engineers-share-the-cores)).

This design moves two goals forward:

- **Reliability.** A full disk stops all work across Conductor, not just one Card. A bounded store with an active remover prevents disk exhaustion.
- **Legibility.** A reader finds the size limit and remover of every store in one place, right beside the store definition.

The [decision log](../../docs/decisions/README.md) holds why each rule of this guide is as it is.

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

The module that owns each store declares its size limit and remover in its moduledoc, as a `**Bound:**` paragraph and a `**Remover:**` paragraph. A script or a config file declares its store in its comments. The store test (`test/architecture/stores_declare_bounds_test.exs`) fails, and names the store, when one of these has no declaration: a table of the database, a module that writes a file, a script of `priv/` that sends output into a file, or a config file that gives Logger a file. A module that names a table declares it by its name.

A declaration may say that a store has no remover yet. The store test does not judge the words, so a person reads each "none yet" as a gap.

The TechLead writes a failing test whenever a table of storage differs from these rules, then an Engineer changes the table until the test passes.

---

### The Stores of Deploy

Deploy keeps at most nine files in `~/conductor`: a build log, a server log, an old server log and a smoke result for each copy, and `deploy-failed`. Each Deploy writes the build log and the smoke result of its copy new. The build log keeps the last 10 MB of the build output; then the server of the copy adds only the lines it writes before Logger starts and as it ends. Logger writes the server log, and moves it to the old server log, compressed, when it passes 10 MB. So the two server logs of a copy hold at most 20 MB, and the server logs of both copies at most 40 MB, after any uptime. The journal of systemd holds only the output of each start at boot and a crash before Logger starts. A user unit cannot set a journal size, so journald's own limit bounds the unit's journal: `SystemMaxUse` of the system `journald.conf`, by default 10% of the file system and at most 4 GB. journald removes the oldest entries when the journal passes it.

---

### The Jobs Table

Oban keeps each Command as a job in its jobs table, `oban_jobs`, which `ObanUniqueJob` owns. A job stays while its Card is open, so the Card's start job keeps a second start out. After 1,000 Card runs the table holds about 900 jobs, about 3 MB: the jobs of the open Cards, and the jobs of the last 30 days that name no Card, such as the redraw of the roadmap. Two removers keep it there. When a Card steps into Done, the StateKeeper deletes its row and its jobs that ran in one transaction, and after each later Poller pass it deletes the jobs that the Card's Done Commands left, until no job of the Card waits. Oban's Pruner deletes each job that ran more than 30 days ago.

---

### The Action Log

The StateKeeper keeps the Action log in the table `actions`: one entry for each run of a Command, at about 300 B. A Card run gives about 30 entries. The log of an open Card stays whole, so the Owner and the TechLead read every action on it. Once a day the StateKeeper deletes the log of each Card that is not open when its newest entry is 30 days old, and each entry of a key that is not a Card, such as the roadmap, when it is 30 days old. In the worst case 1,000 Cards close within 30 days: the table then holds about 30,000 rows, about 9 MB. The keys that are not Cards add about 750 rows in 30 days. The jobs table cannot hold the log: its remover deletes the jobs of a Card when the Card steps into Done.

---

### The Burn-down

The StateKeeper keeps the daily Burn-down of the roadmap milestone in the table `burn_downs`: one row for each day of the Owner's time zone, with the count of the milestone's Cards, closed and open, at about 50 B. It saves the row of a day at the first Clock Fact of that day after a `Dependencies` Fact, and a day on which Conductor did not run gets no row. Each save deletes the rows older than the day and the 29 days before it, so the table holds 30 rows or fewer after any uptime. (kept by `test/conductor/core/burn_down_test.exs`)

---

### The Engineers Share the Cores

On Sat 2026-12-12 six Engineers and the CI runner kept the workstation's 14 threads 95% busy, and four pull requests waited 15 to 30 minutes each for CI. Each BEAM started one scheduler for each thread, so six test runs asked for about 84 schedulers on 14 threads, and the machine spent its time switching between them ([conductor#456](http://127.0.0.1:3000/dendral/conductor/issues/456)). So each Engineer and each CI job takes a fixed share, and the heavy runs take turns:

1. **Each Elixir run of an Engineer takes its share of schedulers.** Each start of an Engineer writes the shims `mix` and `make` first on its PATH. At each run the shim reads the Setting `schedulers_per_engineer` (4 at the start) from the API, and sets ERL_FLAGS to `+S n:n +SDcpu n:n`, so each BEAM of the run uses n schedulers. A Setting that the Owner saves holds at the next run (kept by `test/features/conductor_456_test.exs`).
2. **At most a few heavy runs go at once.** `mix precommit`, `make baselines` and the browser tests take one of the `heavy_runs_at_once` slots (3 at the start) of a slot folder that all Engineers share. A fourth run prints "waiting for a heavy-run slot" once, and starts when a slot frees (kept by `test/features/conductor_456_test.exs`).
3. **An Engineer never waits forever: a slot frees when its run ends or dies.** A slot is an OS file lock (`flock`) that the run holds on its open file, not a count kept in memory, so the kernel frees it with the run (kept by `test/architecture/heavy_run_slot_frees_test.exs`).
4. **Each CI job also takes a fixed share: CI and the Engineers never fight for the same cores.** Each workflow sets ERL_FLAGS to 3 schedulers, so the runner's 4 jobs at once use 12 of the 14 threads. The browser tests run one Playwright worker (kept by `test/architecture/ci_jobs_take_a_share_test.exs`).

The Controls page shows both Settings, and the Owner saves them as the other Settings ([UI and Operations](ui-and-operations.md#3-controls-and-token-tracking)). The slot folder holds one empty file for each slot, at most 20, and each run uses them again.
