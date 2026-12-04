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

The module that owns each store declares its size limit and remover in one place. A build check warns first when a store has no declaration, and fails the build later ([Changing Code](changing-code.md#applying-expand-and-contract-to-new-checksteps)).

The TechLead writes a gap test whenever a table of Storage differs from these rules, then an Engineer changes the table until the gap test passes.

---

### The Stores of Deploy

Deploy keeps at most seven files in `~/conductor`: a build log, an old build log and a smoke result for each copy, and `deploy-failed`. Each Deploy writes them new, and deletes the old build log of its copy. The server of a running copy adds its output to its build log, which rotates at 10 MB: the full log becomes the old build log. Build output over 10 MB keeps only its last 10 MB. So the two logs of a copy hold at most 20 MB, and the logs of both copies at most 40 MB, after any uptime ([the decision](../../docs/decisions/20261204153048-server-log-rotates.md)).
