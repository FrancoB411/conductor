# Decision Log

This folder holds the decision log of Conductor. Each file records one decision.

To find, write or replace a record, read [dendral/guides `decision-log.md`](http://127.0.0.1:3000/dendral/guides/src/branch/master/decision-log.md).
Search this folder before you make a design choice. After you make one, add a record in the same pull request.

Name a new record by its UTC time and a slug, the way Ecto names a migration: `YYYYMMDDHHMMSS-<slug>.md`.
Take the time with `date -u +%Y%m%d%H%M%S`. Do not give a new record a number. This rule replaces the numbering rule
of the decision-log guide ([the decision](20261204143036-timestamp-decision-names.md)). The old numbered records keep
their names.

A new record has no "Date:" line. The timestamp in its name is its one date. Write the other three parts: Context,
Decision and Consequences. The old records keep their "Date:" lines.
