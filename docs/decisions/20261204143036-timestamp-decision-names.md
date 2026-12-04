# A New Decision Record Takes a UTC Timestamp as Its Name

## Context

The decision-log guide says: take the highest number in the log, and add one. That rule reads master only, and
Cards run in parallel. Six open pull requests each added a record numbered 0024 (conductor#106), and the TechLead
gave each branch its own number by hand. Later, two open pull requests each added a record numbered 0035.

A first design added a CI check. The check read the open pull requests from the Gitea API and failed the one that
took a used number. The Owner rejected it: "Make the change so we do not have to deal with the additional code and
moving parts to maintain. Just do it the way a log does it."

## Decision

The Owner decided that each new decision record is named by its UTC time and a slug, the way Ecto names a
migration: `docs/decisions/YYYYMMDDHHMMSS-<slug>.md`, for example `20261204143036-timestamp-decision-names.md`.
The Engineer takes the time with `date -u +%Y%m%d%H%M%S` when it writes the record. A new record has no number.

- **No collision:** two parallel Cards write their records at different seconds, so their names differ.
- **Decision order:** the name sorts by time, and UTC keeps that order over a daylight-saving change.
- **No check to maintain:** no workflow, script or API call keeps the names unique.

The old records keep their numbered names, so every link to them still works.

## Consequences

- A pull request never has to renumber its record, and a link to a new record never points to another record.
- The numbered records (0001 to 0037) sort before the timestamped records, so the folder stays in decision order.
- A link to a new record names the whole file, not a short number such as "ADR 0035".
- A new record has no "Date:" line: the timestamp in its name is its one date. The old records keep theirs.
- The decision-log guide of dendral/guides still says "take the highest number, and add one". Conductor cannot
  change that file, so `docs/decisions/README.md` states the new rule until the Owner changes the guide.
