# The Restart of One Engineer Is an API Command, and Its Tool Is the Tool That Runs It

**Status:** accepted. The Engineer of
[card 212: The Owner or the TechLead restarts one Card's Engineer, or swaps its model or its AI Coding Tool, while the other Engineers keep running](https://git.dendral.net/dendral/conductor/issues/212)
chose items 1 to 4, against the alternatives below. The Owner checks them at the pull request review.

## Context

A stuck Engineer, an Engineer on the wrong model, or an Engineer that lost a connection had two ways out: take the
Card off the Board, or type into its `tmux` session by hand. The config named one AI Coding Tool for every Engineer,
and `claude` started with its default model.

## Decision

1. **The restart is a Command of the API.** `POST /api/commands/restart_engineer` takes the Card, and an optional
   model and tool. The Authorizer allows the Owner and the TechLead. The restart changes the OutsideWorld, so
   ObanUniqueJob runs it ([Boundary](../../guides/architecture/boundary.md#the-rules), rule 5), unlike
   `run_check_again`. Its fingerprint holds the time of the Clock, so each request restarts once.
2. **The API checks the names before it keeps the Command.** A wrong model or tool gets 422 at once, with the listed
   values. Rejected: a check in the Command only, which answers 202 to a request that does nothing. The Command checks
   again, as the config can change between the two.
3. **The tool of a Card is the tool that runs its Engineer.** The config lists the tools by name
   (`:engineer_tools`), and the Engineer Adapter asks each listed tool whether it runs the Card. A Card that no tool
   runs gets the default tool. Rejected: a Fact of the tool of each Card in the StateKeeper, which the Adapter may not
   read, and which every Command would have to pass. The ceiling is a shortcut tag: a Card whose Engineer ended goes
   back to the default tool. The upgrade path is
   [card 159: A developer or their agent builds a new Conductor Adapter from the docs alone](https://git.dendral.net/dendral/conductor/issues/159),
   which adds the second tool.
4. **The model of a Card is a file beside its clone.** ClaudeCode writes `<repo>-<n>.model` at a restart that names a
   model, and each start reads it, so a start after a crash keeps the model. The Stop deletes it. Rejected: the model
   for the life of the session only, which a crash would lose without a word.

The reset of the connections of one Engineer is not built: the Card left its design to the TechLead before Build, and
no design came. ROADMAP.md keeps it under "Not placed yet".

## Consequences

- The Owner and the TechLead fix one Engineer with one Command; the other Engineers keep their sessions.
- A restart keeps the clone, as [the Engineer ends with its work](20261204162842-engineer-ends-with-its-work.md) says.
- With one tool in the config, the Engineer Adapter asks no tool which tool runs a Card, so it runs no more commands
  than before.
