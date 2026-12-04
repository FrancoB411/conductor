# Decision Log

This folder holds the decision log of Conductor. Each file records one decision.

To find, write or replace a record, read [dendral/guides `decision-log.md`](http://127.0.0.1:3000/dendral/guides/src/branch/master/decision-log.md).
Search this folder before you make a design choice. After you make one, add a record in the same pull request.

Cards run in parallel, so two pull requests can pick the same number. CI checks the number of each new record.
It fails a pull request when master or another open pull request holds that number, and it names that record
([ADR 0035](0035-unique-decision-numbers.md)). Then take the next number that no open pull request holds.

See [0001-record-decisions.md](0001-record-decisions.md) for an example.
