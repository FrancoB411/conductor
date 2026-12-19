# The API Serves MCP Itself, With No MCP Library

**Status:** accepted. The Engineer of
[card 311: The TechLead sends Conductor's Commands and Queries as MCP tools that the AI Session Adapter gives it](https://git.dendral.net/dendral/conductor/issues/311)
chose it against the alternatives below. The Owner checks it at the pull request review.

## Context

A TechLead that Conductor starts could not send a Command: its prompt named `POST /api/commands/...`, and the tool
policy refuses each command that names the token folder, so the TechLead had no token to send. The Owner's design
(card 311) has the API serve each Command and Query that the TechLead's Role may call as an MCP tool, and the AI
Session Adapter give the TechLead's session that server, with the token in Claude Code's own header option. The Card
asks for a maintained Elixir MCP server library if one fits.

The route needs four messages of MCP: `initialize`, `ping`, `tools/list` and `tools/call`. Each one stands alone. The
route must sit behind the Authenticator (Boundary rule 2), list the tools of the caller's Role only, and run each call
through the route of its Command or Query, so the Authorizer sees it as it sees every request.

## Decision

1. **The API answers MCP itself.** `Conductor.Inputs.API.MCPRoute` takes one JSON-RPC message in each `POST /api/mcp`
   and answers it with one JSON reply. It keeps no session and opens no event stream. It runs after
   `Conductor.Inputs.API.Pipeline`, as each route does.
2. **One answer for both routes.** `CommandRoute.run/3` and `QueryRoute.run/3` give the status and body of a
   Command or Query. The REST route sends that answer, and the MCP route sends it as the text of a tool result. A
   refusal is a tool result with `isError`, so the TechLead reads the reason.
3. **The tool list comes from the code.** Each Command module that a Role sends through the API declares `tool` with
   its arguments (`Conductor.CommandFiles`, [Commands found when Conductor compiles](20261205170116-commands-found-when-conductor-compiles.md)).
   The text of each tool is a prompt file, `priv/prompts/tools/<name>.md`. The route lists only the tools whose action
   the Authorizer allows the caller's Role.

## Alternatives

- **`anubis_mcp` 2.2 (the maintained successor of `hermes_mcp`).** Rejected: it does not fit. It runs its own server
  process with a session registry and a supervisor, so Conductor would hold a new store of sessions to bound and
  remove. It lists the tools of one server for every caller, and a list by Role needs its request handler overridden.
  It adds `finch`, `peri` and `telemetry` and its own protocol eras. The API needs four stateless messages.
- **A Bash call with the token from a helper script.** Rejected by the Owner's design: modules.md, section 7 keeps
  each command in the repo's code, and the model would see a command that reads the token.

## Consequences

- A new Command for the TechLead adds `tool` to its module and one prompt file; the TechLead's session prompt needs no
  edit. A new Query adds one entry to `Conductor.Inputs.API.Tools`.
- A future feature of MCP that needs a session, such as a server notice, needs a new record: a library may fit then.
