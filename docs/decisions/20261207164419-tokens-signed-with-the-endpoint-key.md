# Tokens Are Signed With the Endpoint's Key, Which Survives a Start by Hand

**Status:** accepted. The Owner decided it on Mon 2026-12-07, about 12:05 PM EST, in
[card 311: The TechLead sends Conductor's Commands and Queries as MCP tools that the AI Session Adapter gives it](https://git.dendral.net/dendral/conductor/issues/311),
Design item 6. It replaces item 5 of [0029](0029-api-and-authenticator.md).

## Context

Since [0029](0029-api-and-authenticator.md), a secret that Conductor kept only in memory signed each token. A start by
hand made a new secret and ended every token; a Deploy handed the secret to the standby in its environment. On Mon
2026-12-07 two starts by hand (9:49 and 10:29 AM) ended the token of the running Engineer of conductor#124: its hooks
got about 115 `401`s from 10:07 AM, and the Engineer fell to a permission dialog. The secret protected nothing while
the TechLead runs as the Linux user of Conductor. The Owner: "What we're trying to prevent is engineers and tech leads
going rogue, not the people who own the computer."

## Decision

1. **The Endpoint's key signs each token.** `Conductor.Tokens` signs and checks with the `secret_key_base` of
   `ConductorWeb.Endpoint`, which each copy loads from `~/conductor/secret-key-base` (mode 600) at its start. The
   salts keep the Engineer token and the TechLead token apart, as before.
2. **No secret in memory and no hand-over.** `start_secret/0`, `hand_over_env/0` and `CONDUCTOR_TOKEN_SECRET` are
   gone. Both copies of a Deploy load the same key.
3. **The key file is a secret file.** Each Engineer runs as its Card's Linux user and cannot read it. The tool policy
   rule `secret_file` refuses it to the TechLead, a shortcut until conductor#271 gives the TechLead its own Linux user.

## Alternatives

- **Keep the secret in memory.** Rejected by the Owner: it ends every token at each start by hand, and stops no
  session that the Linux user of Conductor runs.
- **A key file of its own for the tokens.** Rejected: the Endpoint's key file exists already, with the same owner and
  mode, and a second file adds a second thing to keep.

## Consequences

- A start by hand and a Deploy keep every token. An Engineer token still ends when its Card leaves Build and Review.
- A person who reads `~/conductor/secret-key-base` can sign a token. Only the Linux user of Conductor can read it.
