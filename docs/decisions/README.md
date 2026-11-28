# Decision Log

This folder holds the decision log of the repo.
Each file is one record of one decision.

## Why the Log Exists

The log is the one place where a session looks up why the project is the way it is.
Without it, decisions stay in card comments and changelog notes, and a session cannot find them.

## When to Write a Record

Write a record when one of these occurs:

- A card changes a locked file (for example `engineering-guidelines.md` or `PHOENIX.md`).
- A card makes a design decision: it picks one approach and rejects others.
- The Owner makes a decision about the project.

Write the record in the same PR as the change.

## How to Find a Record

1. Search this folder before you make a design choice. For example: `grep -ril "<term>" docs/decisions/`.
2. Read each record that the search finds.
3. Follow the newest record. A newer record can replace an older one.

## How to Add a Record

1. Find the highest number in this folder.
2. Add one Markdown file with the next number: `NNNN-short-title.md` (for example `0002-use-oban-for-jobs.md`).
3. Write the four parts of the Architecture Decision Record format:
   - **Date:** the day of the decision.
   - **Context:** the problem and the facts that cause the decision.
   - **Decision:** what was chosen.
   - **Consequences:** what changes after the decision, good and bad.
4. Do not edit the decision of an old record. To change a decision, add a new record and name the old record it replaces.

See [0001-record-decisions.md](0001-record-decisions.md) for an example.
