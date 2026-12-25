# The Secret Filter Reads Escaped Quotes

**Date:** Fri 2026-12-25

**Status:** accepted. The TechLead picked the option in
[card 756: Conductor hides a secret behind quotes and escaped quotes too, instead of only a login header with a bare name](https://git.dendral.net/dendral/conductor/issues/756),
and the Owner moved the Card into Build. The Engineer of card 756 decided items 3 and 4.

This record replaces item 4 of
[The Secret Filter Knows the Whole Login Header and the Elixir Map](20261224142211-the-secret-filter-knows-the-whole-header-and-the-elixir-map.md).

## Context

Both filters read a quote only at the start and the end of a value. So they showed a login header with its name in
quotes, a map inside an inspected string, and the rest of a value after an escaped quote.

## Decision

1. **Both filters read an optional quote, plain or escaped, around the name and the value.**
2. **A value in quotes ends at its own closing quote, not at an escaped one.**
3. **The header rule reads a comma after the name only in an entry such as `{"authorization", "value"}`.** A sentence
   that lists header names has no such bracket, so it stays.
4. **`scripts/conductor` reads the whole text at once, not line by line.** Elixir prints a long value on the line after
   its name, and the shell filter showed that value.
5. **One table of spellings tests both filters.** It is in `test/conductor/conductor_command_test.exs`.

## Alternatives

- **Add the name of the header to the list of secret names.** Rejected: the value holds two words, and a sentence with
  that word would lose its next word.
- **Hide the whole line.** Rejected: the reader loses the error beside the secret.

## Consequences

- A new spelling of a secret is a new line of the table, and both filters must hide it.
- A list of words that starts with the name of the header, such as `["authorization", "accept"]`, loses its second word.
- The shell filter reads a string that Elixir inspected at most twice. `Redact` reads a value at any depth.
