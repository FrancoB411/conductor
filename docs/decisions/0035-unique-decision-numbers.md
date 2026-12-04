# 0035: A CI Check Keeps Each Decision Number Unique

**Date:** Fri 2026-12-04

## Context

The decision-log guide says: take the highest number in the log, and add one. That rule reads master only, and
Cards run in parallel. Six open pull requests each added a record numbered 0024 (conductor#106). The TechLead gave
each branch its own number by hand. Master holds an earlier duplicate too: two records are numbered 0020.

The Card allowed two designs:

1. A check in CI that compares a new number with master and with the other open pull requests.
2. A number that cannot collide, for example the Card's number in the file name.

## Decision

Conductor uses the check. The workflow `decision-numbers.yml` runs `scripts/check-decision-numbers.sh` on each pull
request, also on a docs-only one. The check fails when the pull request adds a record whose number master or an
older open pull request (a lower pull request number) holds already. It names that record and that pull request.
The older pull request keeps the number, so two pull requests never both fail on one number.

We rejected the Card number in the file name:

- The decision-log guide of dendral/guides sets the numbering for every repo. A new name scheme in Conductor alone
  changes a locked file, or makes Conductor differ from the other repos.
- One Card can write two records, so the Card number alone is not unique either.
- The log stays in decision order, and the links to the old records keep their names.

## Consequences

- A second pull request with a used number fails CI and names the first, so its Engineer takes the next free number
  before a review. Each link points to one record.
- The check reads the open pull requests from the Gitea API with the token of the CI run.
- A younger pull request can take a number first and merge first. Then the older pull request fails on master, and
  its Engineer renumbers it. The check never lets two records with one number merge.
- The check does not rename the two records numbered 0020 on master. A new record never takes 0020.
