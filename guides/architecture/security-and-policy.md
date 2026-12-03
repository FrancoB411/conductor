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
5. **The Authorizer checks the grant.** The tool policy is data: a list of deny rules. When a deny rule matches a command, the Authorizer asks the StateKeeper for a live grant of the Owner for that command. A live grant lets the command run.
6. **The Authorizer checks each command of a session.** The same policy says which commands the TechLead and an Engineer may run, and names the tool that replaces each refused command. The Owner lifts one refusal with a grant. [The Tool Policy](tool-policy.md) explains the rules, the hook and the override.

---

## 3. Engineer Isolation and Tokens

Conductor keeps each Engineer apart from the others:

- **One Linux user for each Card.** Conductor creates a Linux user for each Card (`card-<repo>-<n>`). The Engineer runs its AI Coding Tool and its shell commands as that user.
- **Conductor removes the Linux user when it stops the Engineer.** When the TechLead stops an Engineer, or the Owner withdraws its Card, Conductor first pushes the Engineer's unpushed work, and then deletes the Linux user of the Card ([Card Lifecycle](card-lifecycle.md#5-append-only-marker-comments-and-board-sync)).
- **A secret in memory signs every token.** No file holds it. A start by hand makes a new secret and ends every token. A Deploy hands the secret to the new copy. Each kind of token has its own salt.
- **The API refuses a browser.** So a web page cannot act as the Owner.
- **An Engineer token ends with its Card.** The Authenticator accepts it only while its Card is in Build or Review ([decision 0029](../../docs/decisions/0029-api-and-authenticator.md)).
- **The Linux user and the token must agree.** A Card's Linux user sends the token of its own Card.
- **An Engineer token names one Card.** The Authorizer allows an Engineer to send hooks or ask questions only for the Card in its token. The Authorizer refuses a call for any other Card.

---

## 4. The Lock

Conductor runs one working copy at a time:

1. **Conductor takes the lock.** A copy takes the file `~/conductor/lock/conductor.lock` with `flock`. The lock folder belongs to the Conductor system user, with mode `0700`. A copy refuses any other folder.
2. **The working copy does the work.** Only the copy that holds the lock runs the StateKeeper, Oban and the Pollers. A standby waits for the lock only after its smoke test passed.
3. **The other copy waits.** A copy that has no lock waits, and tries again every second.
4. **The kernel frees the lock.** When the working copy stops in a Deploy or a RollBack, or when it crashes, the kernel frees the lock. The waiting copy takes the lock at once and becomes the working copy.

---

## 5. Owner Steps and Grants

The Owner alone does these steps:

- The Owner approves a Card by its move into Build, and merges an Irreversible Card ([The Owner's Two Approvals](card-lifecycle.md#the-owners-two-approvals)).
- The Owner makes each grant.

**Locked files:** A Card names each locked file that it changes, and the move into Build approves the change.

**Grants:** A grant is the Owner's one-time yes for one command that a deny rule of the [tool policy](tool-policy.md) matches. Only the Owner makes a grant. It lasts `write_grant_max_min` minutes. A grant never approves a Card.

---

## 6. Under the Hood

Developers working on the codebase find these parts in `lib/`:

- **Authenticator and Authorizer:** `Conductor.Inputs.API.Authenticator` proves who each caller is. `Conductor.Authorizer` maps accounts to Roles, and Roles to allowed Commands and Queries.
- **Grants:** `Conductor.Authorizer.Grant` makes and checks each grant.
- **Tokens:** `Conductor.Tokens` signs and checks each token.
- **The door:** `Conductor.Inputs.API.Router` holds every route. `Authenticator.ProcNet` reads the caller's Linux user.
- **The lock:** `Harness.VersionSwitcher.Lock` holds the lock file and the lock port.