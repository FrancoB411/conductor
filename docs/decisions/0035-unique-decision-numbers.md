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
request, also on a docs-only one. `scripts/open-pull-requests.sh` reads the open pull requests from the Gitea API, and
fails the run when the API does not answer with a JSON list. The check fails when the pull request adds a record whose
number master or another open pull request holds already. It names that record and that pull request.

Of two open pull requests with one number, the one whose record commit came later fails. A tie goes to the lower pull
request number. So the pull request that took the number first stays green, and the other one fails, in whichever
order their CI runs come.

We rejected the Card number in the file name:

- The numbering rule needs a change to the decision-log guide, which dendral/guides owns. A new name scheme in
  Conductor alone makes Conductor differ from the other repos.
- One Card can write two records, so the Card number alone is not unique either.
- The log stays in decision order, and the links to the old records keep their names.

## Consequences

- A pull request that takes a used number fails CI and names the pull request that took it first, so its Engineer
  takes the next free number before a review. Each link points to one record.
- The check reads the open pull requests from the Gitea API with the token of the CI run. When the API fails, the
  run fails; it never passes on an empty list.
- The commit time comes from the machine that made the commit. A record commit made earlier but pushed after the
  other pull request's last CI run leaves both pull requests green. When one of them merges, the PR current check
  makes the other merge master, and its new run then fails on the record that master holds.
- The two records numbered 0020 on master keep their names. The check fails a new record numbered 0020.
