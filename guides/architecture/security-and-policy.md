# Security and Policy

## 1. Purpose and Goals

This document explains how Conductor checks access and protects sensitive changes.

This design moves three goals forward:

- **Reliability.** One copy of Conductor holds the lock, and only that copy does the work.
- **Legibility.** The Authenticator proves every caller at the API, in one place. The permissions live in one place, the Authorizer.
- **Velocity.** Each Engineer proves who it is with a signed token for its own Card.

### The Boundary

Everything from the OutsideWorld enters Conductor through the API or through a pull Sensor ([Boundary](boundary.md#the-rules)). Conductor gives each a different level of trust:

- **The API:** Roles send Commands and Queries, and outside systems send webhooks, through the API. The Authenticator proves who sends each request before Conductor takes it.
- **The pull Sensors:** Each pull Sensor reads one outside tool that Conductor trusts. The Sensor sends what it reads to the StateKeeper as Facts. A push Sensor takes only the webhooks that the API hands it. [Modules](modules.md#1-conductorinputs-libconductorinputs) lists each Sensor.
---

## 2. Authentication and Authorization

**Account, Role and Scope.**
- **Account:** who sent a request, such as `dendral-tech-lead` or one Engineer's session.
- **Role:** the job an Account holds: Owner, TechLead or Engineer. The policy names what each Role may do.
- **Scope:** a struct that holds the Account and its Role for one request (Phoenix scopes). A Command that the CommandPicker selects runs with the system Scope.

**How a request is checked.** An Account reaches Conductor only through the API. The Authenticator proves the Account and builds its Scope. Every Command and Query takes the Scope as its first argument and asks the Authorizer. The Authorizer asks its LetMe policy whether the Role may run it. A rule that needs more than the Role, such as "an Engineer changes only its own Card", also reads the Account or the Card. The policy allows the system Scope by the card rules.

1. **The Authorizer denies by default.** It refuses an action unless a rule of its policy allows it. The API answers `403` to a refused request.
2. **The Authenticator finds the Account from the kernel.** It reads the system user that owns the local connection and maps it to an Account. The Authorizer maps each Account to a Role.
3. **The Authorizer checks the Role.** Its policy names the Commands and Queries that each Role may call. The Roles are the Owner, the TechLead and the Engineer. The Owner may call every action.
4. **The Authenticator checks the token.** For a script call, it checks the Engineer token or the TechLead token, and answers `401` for a missing, expired or invalid token.
5. **The Authorizer checks the grant.** When a Command of the TechLead needs a grant, the Authorizer sends a Query to the StateKeeper for a grant of the Owner for that Command and that Card.
6. **The Authorizer checks each command of a session.** The same policy says which commands the TechLead and an Engineer may run, and names the tool that replaces each refused command. The Owner lifts one refusal with a grant. [The Tool Policy](tool-policy.md) explains the rules, the hook and the override.

---

## 3. Engineer Isolation and Tokens

Conductor keeps each Engineer apart from the others:

- **One Linux user for each Card.** Conductor creates a Linux user for each Card (`card-<repo>-<n>`). The Engineer runs its AI Coding Tool and its shell commands as that user.
- **Conductor removes the Linux user when it stops the Engineer.** When the TechLead stops an Engineer, or the Owner withdraws its Card, Conductor first pushes the Engineer's unpushed work, and then deletes the Linux user of the Card ([Card Lifecycle](card-lifecycle.md#5-append-only-marker-comments-and-board-sync)).
- **A secret in memory signs every token.** Conductor makes a new random secret at each start, keeps it only in memory, and signs each token with it through `Phoenix.Token`. No file holds the secret, so a restart of Conductor ends every token. Conductor uses one salt for Engineer tokens and another salt for TechLead tokens, so the Authenticator accepts each token only as its own kind.
- **The API takes no request from a browser.** The Authenticator refuses a request with an `Origin` or a `Sec-Fetch-Site` header, a body that is not JSON, and a Role's request to a host that is not this machine. So a page of another site cannot act as the Owner through his browser.
- **An Engineer token ends with its Card.** Conductor signs a new Engineer token at each start of the Engineer. The Authenticator accepts the token only while its Card is in Build or Review. No token ends on a clock ([decision 0029](../../docs/decisions/0029-api-and-authenticator.md)).
- **The Linux user and the token must agree.** A Card's Linux user must send the Engineer token of its own Card. While every Engineer runs as the Linux user of Conductor, the token alone tells the Engineers apart.
- **An Engineer token names one Card.** The Authorizer allows an Engineer to send hooks or ask questions only for the Card in its token. The Authorizer refuses a call for any other Card.

---

## 4. The Lock

Conductor runs one working copy at a time:

1. **Conductor takes the lock.** When a copy of Conductor starts, it takes the lock file `lock/conductor.lock` with `flock`, and the lock port (`4199`). The folder of the lock file belongs to the Conductor system user, with mode `0700`.
2. **The working copy does the work.** The copy that holds the lock runs the StateKeeper and the workers, and answers on the front door port (`4100`).
3. **The other copy waits.** A copy that has no lock waits, and tries again every second.
4. **The kernel frees the lock.** When the working copy stops in a Deploy or a RollBack, or when it crashes, the kernel frees the lock. The waiting copy takes the lock at once and becomes the working copy.

---

## 5. Owner Steps and Grants

The Owner alone does these steps:

- The Owner starts a Card, by moving it to Build on the Board ([Card Lifecycle](card-lifecycle.md#5-append-only-marker-comments-and-board-sync)).
- The Owner approves the newest commit of a pull request that changes a locked file. The permissions file lists the locked files.
- The Owner makes each grant.

**Grants:** Some Commands of the TechLead need a grant from the Owner, for example `move-to-ready`, `reset-step` and an urgent `edit-card` save. A grant is the Owner's one-time yes for one Command on one Card. The Owner makes the grant in the Owner's own terminal, for the exact change the Owner saw. The TechLead can ask for a grant, and only the Owner can make one. A grant lasts a fixed number of minutes (`write_grant_max_min`). The StateKeeper keeps each grant as a Fact of its Card.

---

## 6. Under the Hood

Developers working on the codebase find these parts in `lib/`:

- **Authenticator and Authorizer:** `Conductor.Inputs.API.Authenticator` proves who each caller is. `Conductor.Authorizer` maps accounts to Roles, and Roles to allowed Commands and Queries.
- **Grants:** `Conductor.Authorizer.Grant` makes and checks each grant. `Harness.Card.DraftValidator` asks `Conductor.Authorizer.Grant` for a grant before it saves a draft that failed validation.
- **Tokens:** `Conductor.Tokens` signs and checks the Engineer token and the TechLead token with `Phoenix.Token`.
- **The door:** `Conductor.Inputs.API.Router` holds every route of the API. `Conductor.Inputs.API.Authenticator.ProcNet` reads the Linux user of a local connection from `/proc/net/tcp`.
- **The lock:** `Harness.VersionSwitcher.Lock` holds the lock file and the lock port.