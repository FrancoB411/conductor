# A Guide States Its Current Rule and Links the Log Once, and a Record Needs an Owner's Decision or a Rejected Alternative

**Status:** accepted. The Owner approved items 11 and 12 of the design review of card 145, and chose the simpler form of
item 12: "7 yes, 11 yes, 12 yes, simpler." (Fri 2026-12-04). Card 219 builds it.

## Context

The log held 51 records after 7 days. Seven of them recorded an Engineer's build choice with no alternative weighed. The
history of one rule was spread over "Status" lines that patch each other: a reader who wanted to know how Deploy works
today read five records. The shared decision-log guide says "Follow the newest record", but gave no way to find the
newest record of a topic. The guides linked single records inline, so a guide could link a record that a newer one
replaced. The records that agents follow best hold the Owner's words, and the guides held none of them.

## Decision

1. **A guide states its current rule in its own text.** A guide never sends the reader to a record for a rule.
2. **A guide links the decision log once,** at `docs/decisions/README.md`, and links no single record. It names no record
   by its number or its file name either.
3. **A guide's "Purpose and Goals" opens with one quoted line:** the Owner's rule that the guide serves, in the Owner's
   words, with the day the Owner said them.
4. **The log's README lists each topic with its one current record,** and the earlier records of that topic. The
   current record holds the current rule of the topic. An old record stays as written.
5. **A record needs an Owner's decision or a rejected alternative.** An Engineer's build choice with no alternative
   weighed goes in the moduledoc of the module that makes the choice.

## Alternatives

- **Each guide section links the one record that holds its current rule** (the review's own proposal). Rejected by the
  Owner for the simpler form: the guide already states the rule, so a link per section adds no rule and can point to a
  replaced record.
- **A "Replaced by" line at the top of each old record.** Rejected: the shared guide keeps an old record as written.

## Consequences

- A reader learns the current rule from the guide alone, and its history from the one topic row of the log.
- A new record adds one row to the topic table, or becomes the current record of a row. A test fails when a record of
  the folder is in no row, or when a row names more or fewer than one current record.
- A test fails when a guide links a single record, links the log more than once, or loses its quoted line.
- Fewer records: a build choice costs a moduledoc paragraph, not a record. Its reason stays only while the moduledoc
  keeps it.
