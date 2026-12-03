# 0029: One API Proves Each Caller by Its Linux User and Its Token, and a Webhook Is Only a Signal

**Date:** Thu 2026-12-03

**Status:** accepted. The Engineer of conductor#97 posted the design (comment 45537). The TechLead answered for the
Owner on Thu 2026-12-03 (the Owner checks the answers at the pull request review).

## Context

Four waiting Cards need a door into Conductor: the tool policy (conductor#72), the EngineerState Sensor (Card 8), the
Punch list Query (conductor#94) and the TechLead's restart (conductor#68). The router had only a commented `/api`
scope, and no Authenticator existed (ADR 0002). The harness built this door once, and these mistakes cost it:

- A token stayed valid 30 days after its Engineer stopped.
- Each route checked the Card of a token by itself, and only one route called the check.
- The Owner's requests skipped the Authorizer.
- Proof and permission were mixed in one function, and one address took every verb.
- A request was dropped with only a log line, and a hook failed open with exit 0.
- harness#630 removed a timed read before its push arrived in the real run; harness#684 reverted it the next day.

Two facts changed the design:

1. Every Engineer and the TechLead run as the Linux user of Conductor (ADR 0010, ADR 0013). The kernel cannot tell
   them apart today.
2. The harness says that Gitea sends no webhook for a move between Board columns (`Harness.Sensors.Board`). The
   Engineer could not record a real webhook of a Board move before this record (see Consequences).

## Decision

1. **One API, its own boundary.** `Conductor.Inputs.API` is a top-level boundary. `Conductor.Inputs.API.Router` holds
   every route, and `ConductorWeb.Router` forwards `/api` to it. The three kinds have their own method:
   `GET /api/queries/<name>`, `POST /api/commands/<name>` and `POST /api/webhooks/gitea`. Each name has its own
   clause in its route, so no text of a request becomes a module or an atom.
2. **Proof first (401), then permission (403).** The Authenticator plug runs before every route. Each Query and Command
   asks the Authorizer with the proved Scope. The Owner asks the Authorizer too; the policy allows him every action.
3. **Avenue 1A: the Linux user and the token must agree.** The Authenticator reads the Linux user of the local TCP
   connection from `/proc/net/tcp` and `/proc/net/tcp6` (`Authenticator.ProcNet`), as the harness does. Then:
   - The Owner's Linux user (`francob411`, config) is the Owner, with no token.
   - The Linux user of Conductor needs the TechLead token or an Engineer token.
   - A Card's Linux user (`card-<repo>-<n>`) needs the Engineer token of that same Card.
   - Any other Linux user, and a caller from another machine, gets 401.
   A `shortcut:` tag marks that the token alone tells the Engineers apart until each Card has its own Linux user
   (conductor#107). A second `shortcut:` tag marks the read of the Linux user: TCP and a `/proc` lookup, so any local
   process of a Linux user passes as that user; the upgrade is a Unix socket with `SO_PEERCRED` (conductor#107).
4. **The API takes no request from a browser.** The Owner needs no token, so a browser of the Owner, or any local relay
   of his Linux user, could act as the Owner. The Authenticator refuses, with 401, a request with an `Origin` or a
   `Sec-Fetch-Site` header (a browser sends `Sec-Fetch-Site` with each request, a GET too), a body whose content type
   is not exactly `application/json` (alone or followed by `;`), and a Role's request whose `Host` is not
   `localhost`, `127.0.0.1` or `::1` (a page of a rebound domain). A form of another site cannot send a JSON body without a CORS ask, which the API does
   not answer. A local relay that is not a browser (a port forward, socat) still passes as the Owner; the Unix socket
   of conductor#107 ends that.
5. **Tokens and their life.** `Conductor.Tokens` signs each kind with its own salt of `Phoenix.Token`, with no time
   limit, and with a secret that the application makes at each start of Conductor and keeps only in memory
   (`:persistent_term`). No file holds the secret, and the committed `secret_key_base` signs no token.
   - An Engineer token holds while the StateKeeper's `Column` Fact of its Card is Build or Review. An old Engineer
     token works again when its Card comes back to Build or Review, until Conductor restarts.
   - The TechLead token never ends while Conductor runs.
   - A restart of Conductor ends every token. The ClaudeCode Adapter writes a new Engineer token at each start of an
     Engineer, to `<folder>/.tokens/<repo>-<n>` (mode 600, folder mode 700). An Engineer that keeps running across a
     restart of Conductor gets 401 until its next start.
   - At each start, Conductor writes a new TechLead token to `tech-lead` in the token folder (`<folder>/.tokens`, mode
     600), and the TechLead's session reads it there, with no Owner step. The Owner can also read a new TechLead
     token with the Query `tech_lead_token` (only the Owner may send it). The file gives no new power: the TechLead
     runs as the same Linux user as every Engineer, and each of them could already read any token file and act as
     the TechLead (the limit of conductor#107, below).
6. **Avenue 3A: the Card is in the Scope.** `Scope.for_engineer/1` puts the Card into the Scope. The LetMe
   rule `own_card: true` compares it with the Card of the object, so no route can forget the check.
7. **Avenue 2A: a webhook is only a signal.** The Authenticator checks `X-Gitea-Signature`, the HMAC-SHA256 of the raw
   body with `GITEA_WEBHOOK_SECRET`. The route hands the Card of an issue event to the Board Sensor, which reads that
   Card from Gitea at once (`Board.read/1`). The 10 s reconcile stays as it is.
8. **No request is dropped in silence.** A Query answers 200 with its result. A kept Command answers 202, and a repeat
   that ObanUniqueJob drops answers 409. A webhook that starts a read answers 202 with the Card. An unknown name
   answers 404, a missing parameter or an event with no Card 422, and a failed read 502. The last route of the API,
   after the Authenticator, answers 404 for a path that no route holds and 405 for a known path with the wrong method.
   Each refusal names its reason. The 502 reply names only the kind of the error; the log holds the full error, which
   can hold Gitea's whole response.
9. **The EventBus hands the API's Commands to ObanUniqueJob** (`EventBus.hand/1`), as it hands the CommandPicker's, so
   ObanUniqueJob stays private to Runtime. The job runs the Command with the system Scope, after the API checked the
   caller's Scope.

## Alternatives

- **Avenue 1B, the token alone.** Rejected: a stolen token works from any process of any Linux user.
- **Avenue 1C, the Linux user alone.** Rejected: the Engineers share one Linux user today (fact 1).
- **A fixed time limit on top.** Rejected by the TechLead: the token is valid while its Card is in Build or Review,
  and no longer.
- **Avenue 2B, the webhook ends the Poller now.** Rejected: harness#630 lost every Build start this way.
- **Avenue 3B, each route compares the Card.** Rejected: the harness left it to each route, and only one route did it.
- **The API routes in `ConductorWeb.Router`.** Rejected: the router then used more than 10 modules (Credo
  `ModuleDependencies`), and the routes of the door would live outside the API.

## Consequences

- Each waiting Card adds only its own route clause in `QueryRoute` or `CommandRoute` (or a webhook route) and its
  policy rule. It writes no door code.
- The 10 s reconcile still runs. A Card that checks webhook delivery over time may slow it.
- **No real webhook of a Board move is recorded.** The session that built this Card could not reach a receiver that
  Gitea can call: Gitea runs on another host, and the read of the hook list and a temporary receiver were refused in
  that session. The issue event of the Gitea twin is a `shortcut:` of its shape. If Gitea sends no webhook for a Board
  move, a Board move reaches the CommandPicker on the reconcile, as before.
- Production needs `GITEA_WEBHOOK_SECRET` (in `config/prod-env.names`) and a Gitea webhook that reaches Conductor. A
  `dendral/Dendral-Platform` Card sets both: dendral/Dendral-Platform#742 delivers the webhooks through a reverse
  tunnel and records the real payloads. Until then the API takes no webhook, and says why.
- **The proof is weak between the processes of one Linux user.** Every Engineer and the TechLead run as the Linux user
  of Conductor. So each of them can read every token file in the Engineer folder, and the kernel proof cannot tell
  them apart: an Engineer can act as another Engineer or as the TechLead. Conductor runs as `iex -S mix phx.server` in
  the tmux session `conductor`, as that same Linux user, so any Engineer can also type `Conductor.Tokens.tech_lead()`
  into that iex shell and read a TechLead token, with no ptrace. The kernel proof guards only against other Linux
  users. The secret in memory closes one gap (a token made from the committed `secret_key_base`), not this one.
  conductor#107 gives each Engineer its own Linux user; the Owner accepts this limit until then.
