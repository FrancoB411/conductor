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

Deploy (`Conductor.Runtime.Deploy.Copy`) keeps five files in the Conductor home, `~/conductor`, and writes each one new on each Deploy: the build log and the smoke result of each copy (`build-blue.log`, `build-green.log`, `smoke-blue`, `smoke-green`), and the last failed commit (`deploy-failed`). After 1,000 Deploys the home holds these 5 files only. A copy that a Deploy started adds its server output to its build log while it runs. So that log has no bound yet: it grows with the uptime of the copy, about as fast as the output of the server, until the next Deploy of that copy writes it new. A `shortcut:` tag in `Conductor.Runtime.Deploy.Standby` marks it until conductor#110 rotates the log at a fixed size ([ADR 0028](../../docs/decisions/0028-blue-green-deploy.md)).
