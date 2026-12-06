# 0029: One API Proves Each Caller by Its Linux User and Its Token, and a Webhook Is Only a Signal

**Date:** Thu 2026-12-03

**Status:** accepted. The TechLead answered the design of conductor#97 (comment 45537) for the Owner. The Owner checks
it at the pull request review.

## Context

Four Cards wait for a door into Conductor: conductor#72, Card 8, conductor#94 and conductor#68. No Authenticator
existed (ADR 0002). The harness built this door once, with these faults:

- A token held 30 days after its Engineer stopped.
- Only one route checked the Card of a token.
- The Owner skipped the Authorizer.
- The harness dropped some requests with only a log line.
- harness#630 removed the timed read too early, and harness#684 reverted it.

Every Engineer and the TechLead run as the Linux user of Conductor (ADR 0010, ADR 0013). The kernel cannot tell them
apart.

## Decision

1. **One API.** `Conductor.Inputs.API.Router` holds every route. `ConductorWeb.Router` forwards `/api` to it. The
   routes are `GET /api/queries/<name>`, `POST /api/commands/<name>` and `POST /api/webhooks/gitea`. No request text
   becomes a module or an atom.
2. **Proof first, then permission.** The Authenticator refuses an unproven caller with 401. The Authorizer refuses a
   forbidden action with 403. The Owner also goes through the Authorizer.
3. **The Linux user and the token must agree.** The Authenticator reads the Linux user from `/proc/net/tcp`.
   - The Owner's Linux user is the Owner, with no token.
   - The Linux user of Conductor needs the TechLead token or an Engineer token.
   - A Card's Linux user (`card-<repo>-<n>`) needs the token of its own Card.
   - Any other caller gets 401.
4. **The API refuses a browser.** The Owner needs no token, so a browser page could act as the Owner. The
   Authenticator refuses with 401:
   - a request with an `Origin` or `Sec-Fetch-Site` header;
   - a body that is not `application/json`;
   - a Role's request to a host other than `localhost`, `127.0.0.1` or `::1`.
5. **A secret in memory signs each token.** No file holds it.
   - A start by hand (`make start`) makes a new secret, which ends every token.
   - A Deploy keeps the secret. The copy that works hands it to the standby in the standby's environment.
   - An Engineer token holds while its Card is in Build or Review.
   - The TechLead token holds while Conductor runs.
   - The ClaudeCode Adapter writes the Engineer token to `<folder>/.tokens/<repo>-<n>` at each Engineer start.
   - Conductor writes the TechLead token to `<folder>/.tokens/tech-lead` at each start. The Owner can also read it
     with the Query `tech_lead_token`.
6. **The Scope holds the Card.** The LetMe rule `own_card: true` checks it, so no route can forget the check.
7. **A webhook is only a signal.** The Authenticator checks `X-Gitea-Signature`. The route hands the Card to the
   Board Sensor, which reads the Card from Gitea. The 10 s reconcile stays.
8. **No request is dropped in silence.** Each reply has a status and a reason: 200, 202, 404, 405, 409, 422 or 502.
   The 502 reply names only the kind of the error. The log holds the full error.
9. **The EventBus hands the API's Commands to ObanUniqueJob.** ObanUniqueJob stays private to Runtime.

## Alternatives

- **The token alone.** Rejected: a stolen token works for any Linux user.
- **The Linux user alone.** Rejected: the Engineers share one Linux user.
- **A time limit on tokens.** Rejected by the TechLead: the Card's column ends the token.
- **The webhook replaces the reconcile now.** Rejected: harness#630 lost every Build start this way.
- **Each route checks the Card.** Rejected: in the harness, only one route did.
- **The routes in `ConductorWeb.Router`.** Rejected: Credo `ModuleDependencies` fails, and the door leaves the API.

## Consequences

- Each waiting Card adds only its route clause and its policy rule.
- **No real webhook is recorded yet.** Gitea runs on another host and cannot reach Conductor. The webhook in the
  Gitea twin is a `shortcut:`. dendral/Dendral-Platform#742 adds a reverse tunnel, the webhook secret and real
  recordings. Until then, the API takes no webhook and says why.
- **Each Engineer is its own Linux user (conductor#107, Sat 2026-12-05).** Conductor runs each Engineer as its Card's
  Linux user, `card-<repo>-<n>`, with its token in its own home (mode 0700). So the kernel names the Card of each
  Engineer's call, no Engineer can read another Card's token or the TechLead's, and no Engineer can reach the memory
  that holds the secret of the tokens. An Engineer that a copy before conductor#107 started still runs as the Linux
  user of Conductor until it stops, so that user may still send an Engineer token (conductor#273).
- **The proof is still weak for two callers.** The TechLead runs as the Linux user of Conductor, so it can read every
  token file of that user and type `Conductor.Tokens.tech_lead()` into the iex shell of tmux session `conductor`
  (conductor#271). A local relay, such as socat, can act as the Owner (conductor#272). The Owner accepts these limits
  until then.
