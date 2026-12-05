# Capacity

This guide explains how Conductor bounds every store that it writes to. A store is any location that keeps data between runs: a file, a folder, a database table, a queue, or a log. The module that owns each store declares its maximum size and its remover, so no store fills the host disk.

This design moves two goals forward:

- **Reliability.** A full disk stops all work across Conductor, not just one Card. A bounded store with an active remover prevents disk exhaustion.
- **Legibility.** A reader finds the size limit and remover of every store in one place, right beside the store definition.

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

The TechLead writes a gap test whenever a table of Storage differs from these rules, then an Engineer changes the table until the gap test passes.

---

### The Stores of Deploy

Deploy keeps at most seven files in `~/conductor`: a build log, an old build log and a smoke result for each copy, and `deploy-failed`, which holds at most about 4 KB: the error and the end of the build log, at most 2,000 characters each. Each Deploy writes them new and deletes the old build log of its copy. A Deploy that passes deletes `deploy-failed`. The server of a running copy adds its output to its build log, which rotates at 10 MB: the full log becomes the old build log. Build output over 10 MB keeps only its last 10 MB. So the two logs of a copy hold at most 20 MB, and the logs of both copies at most 40 MB, after any uptime ([the decision](../../docs/decisions/20261204153048-server-log-rotates.md)).

---

### The Jobs Table

Oban keeps each Command as a job in its jobs table, `oban_jobs`, which `ObanUniqueJob` owns. A job stays while its Card is open, so the Card's start job keeps a second start out (ADR 0005). After 1,000 Card runs the table holds about 900 jobs, about 3 MB: the jobs of the open Cards, and the jobs of the last 30 days that name no Card, such as the redraw of the roadmap. Two removers keep it there. When a Card steps into Done, the StateKeeper deletes its row and its jobs that ran in one transaction, and after each later Poller pass it deletes the jobs that the Card's Done Commands left, until no job of the Card waits. Oban's Pruner deletes each job that ran more than 30 days ago ([the decision](../../docs/decisions/20261205042153-done-card-jobs-go.md)).
