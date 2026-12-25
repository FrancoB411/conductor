# The Setup Compares the Root Copy with the Newest Copy

**Date:** Fri 2026-12-25

**Status:** accepted. The TechLead named the options and the pick in
[card 755: The setup of the root copy compares it with the newest of Blue and Green, instead of a false warning after a good setup](https://git.dendral.net/dendral/conductor/issues/755),
and the Owner moved the Card into Build.

## Context

The root step warned when the root copy differed from the copy Blue. Each Deploy goes to the other copy, so Blue is the
newest copy only half of the time. On 2026-12-23 the Owner ran the setup from the newest master while Blue was one merge
behind Green. The setup printed two false warnings, and told the Owner to run the same command again.

## Decision

The root step compares the root copy with the copy that has the newest `smoke-<copy>` file that says "ok". A Deploy
writes that file when the copy passes its smoke test. The warning names the copy.

Rejected alternatives:

- **Warn only when the root copy differs from both copies.** A root copy that is one merge old then gives no warning.
- **Ask the Conductor that runs.** The root step runs before Conductor starts.

## Consequences

- With no smoke file that says "ok", as before the first Deploy, the root step compares nothing and prints no warning.
- `conductor start` updates Blue to the newest master and writes no smoke file. So after such a start, the root step can
  read the older Green until the next Deploy.
