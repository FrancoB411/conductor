# The Secret Filter Knows the Whole Login Header and the Elixir Map

**Date:** Thu 2026-12-24

**Status:** accepted. The TechLead picked the option in
[card 743: Conductor hides a secret in the login header of Gitea and in an Elixir map too, instead of hiding only the word before it](https://git.dendral.net/dendral/conductor/issues/743),
and the Owner moved the Card into Build. The Engineer of card 743 decided item 3.

## Context

`Conductor.Core.Helpers.Redact` hid the first word after `Authorization:`. Gitea takes two words there, `token` and
then the secret. So the filter hid the word `token` and showed the secret. The filter also did not read the `=>` of an
Elixir map, which an error of Elixir prints. The `sed` rules of `scripts/conductor` hid both forms already.

## Decision

1. **The header rule hides the whole value.** The value ends at the closing quote, or at the end of the line.
2. **The rule of a secret name also reads `=>`.**
3. **The rule of a secret name hides a whole value in quotes, with its spaces and its quotes.** `scripts/conductor`
   does this already, and the two filters must give the same result.
4. **The rules of `scripts/conductor` stay as they are.** The test that runs both filters on the same lines now asks
   for the same result.

## Alternatives

- **A list of the known secrets.** Rejected: the filter must need no secret.
- **A library.** Rejected: the module is small and works.

## Consequences

- A text shows no secret of these two forms in a to-do list, a Stop or a log tail.
- A hidden header no longer shows its kind, such as `Bearer`. A header with no quote before it also loses the text
  after its value, up to the end of the line.
- The hooks of a session use the same rules, so they also find the two forms in a reply and in a tool output.
- A new secret form still needs a change in both filters.
