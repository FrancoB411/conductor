# Security and Policy

## 1. Purpose and Goals

> "We were trying to control the bots and we built the prison walls around us as well." (the Owner, 2026-10-23)

This document explains how Conductor checks access and protects sensitive changes.

Each guard keeps an Engineer or a TechLead on its task as the Owner directed it. No guard adds friction for the people who use Conductor ([Why Conductor exists](../../README.md#why-conductor-exists)).

This design moves three goals forward:

- **Reliability.** One copy of Conductor holds the lock, and only that copy does the work.
- **Legibility.** The Authenticator proves every caller at the API, in one place. The permissions live in one place, the Authorizer.
- **Speed.** Each Engineer proves who it is with a signed token for its own Card.

The [decision log](../../docs/decisions/README.md) holds why each rule of this guide is as it is.

### The Boundary

Everything from the OutsideWorld enters Conductor through the API or through a pull Sensor ([Boundary](boundary.md#the-rules)). Conductor gives each a different level of trust:

- **The API:** roles send Commands and queries, and outside systems send webhooks, through the API. The Authenticator proves who sends each request before Conductor takes it.
- **The pull Sensors:** Each pull Sensor reads one outside tool that Conductor trusts. The Sensor sends what it reads to the StateKeeper as Facts. A push Sensor takes only the webhooks that the API hands it. [Modules](modules.md#1-conductorinputs-libconductorinputs) lists each Sensor.
---

## 2. Authentication and Authorization

**Who acts: the account, its role and its scope.**
- **The account:** who sent a request, such as `dendral-tech-lead` or one Engineer's session.
- **The role:** the job an account holds: Owner, TechLead or Engineer. The policy names what each role may do.
- **The scope:** a struct that holds the account and its role for one request (Phoenix scopes). A Command that the CommandPicker selects runs with the system scope.

**How a request is checked.** An account reaches Conductor only through the API. The Authenticator proves the account and builds its scope. Every Command and query takes the scope as its first argument and asks the Authorizer. The Authorizer asks its LetMe policy whether the role may run it. A rule that needs more than the role, such as "an Engineer changes only its own Card", also reads the account or the Card. The policy allows the system scope by the card rules.

1. **The Authorizer denies by default.** It refuses an action unless a rule of its policy allows it. The API answers `403` to a refused request.
2. **The Authenticator finds the account from the kernel.** It reads the system user that owns the local connection and maps it to an account. The Authorizer maps each account to a role.
3. **The Authorizer checks the role.** Its policy names the Commands and queries that each role may call, such as PostChecks, which posts each Check's result on a Card's pull request. The API's MCP route lists to each role, as tools of its session, only the Commands and queries that the policy allows it, and each tool call asks the Authorizer again (conductor#311). The roles are the Owner, the TechLead and the Engineer. The Owner may call every action.
4. **The Authenticator checks the token.** For a script call, it checks the Engineer token or the TechLead token, and answers `401` for a missing, expired or invalid token.
5. **The Authorizer checks the grant.** The tool policy is data: a list of deny rules. When a deny rule matches a command, the Authorizer asks the StateKeeper for a live grant of the Owner for that command. A live grant lets the command run.
6. **The Authorizer checks each command of a session.** The same policy says which commands the TechLead and an Engineer may run, and names the tool that replaces each refused command. The Owner lifts one refusal with a grant. [The Tool Policy](tool-policy.md) explains the rules, the hook and the override.

---

## 3. Engineer Isolation and Tokens

Conductor keeps each Engineer apart from the others:

- **One Linux user for each Card.** Conductor creates a Linux user for each Card (`card-<repo>-<n>`). The Engineer runs its AI Coding Tool and its shell commands as that user. The user's home has mode `0700` and holds all of the Card's files: the clone, the Engineer token, the Claude login and the files of its hooks. So the kernel refuses each read of another Card's files.
- **The name of the user is lowercase.** The Linux user of a Card is `card-<repo>-<n>` in lowercase, also for a repo with capitals such as `Dendral-Platform`, because the root helper refuses a user name with capitals. The `tmux` session of the Engineer has the same name (kept by `test/features/conductor_327_test.exs`).
- **One builder and one parser of the name.** One function builds the name from the Card, and one function reads the Card back, with the capitals of its repo as the Board gives them (`engineer_name/1` and `card_of/2` in `lib/conductor/scope.ex`). Only the Inputs, which hold the Board's Cards, read a Card from a name, and they hand the Card on to each Command and Adapter. No other code builds or parses the name, so the name and its Card never drift (kept by `test/conductor/scope_test.exs`).
- **Only a small root helper needs root.** The root helper `session-user-root.sh` makes and removes a Card's user. A sudo rule pins the helper by its sha256, so sudo refuses a changed copy. Conductor runs every other step as its own Linux user, and acts as the Card's user with `sudo -u`. The Owner runs `scripts/setup-session-helper.sh on <conductor user>` once: it installs a root-owned copy of the setup, the unit `conductor` of systemd and the command `conductor` ([UI and Operations](ui-and-operations.md#4-blue-and-green-deploys-and-rollback), step 7).
- **The root step repairs the root setup at each start.** Before each start of Conductor, systemd runs the root step as root. It installs each part that is missing or changed: the group `dendral-cards`, the helper, the tool pins `session-tools.conf`, the sudo rules and the command. The tool pins name the Podman and the tmux that root builds from the root copy of Conductor's `flake.nix`, each kept from garbage collection by an out-link `/usr/local/lib/conductor/<tool>`. The helper runs that Podman, and `conductor attach` that tmux. The pins also name VictoriaMetrics and node_exporter. The units `conductor-metrics` and `conductor-node-exporter` run them from the root copy. Each unit runs as a user of its own with no rights. When a pinned tool is gone, the root step builds it again, or the start fails. So a script of another repo that deletes the rule stops the Engineers only until the next start.
- **The root step runs only a root-owned file.** The unit runs the root step from the root copy, `/usr/local/lib/conductor`, never from a file of the repo. The step refuses to run, or to build the flake of the root copy, from a file that root does not own, or that a group or another user can write. So no file that the Conductor user can change runs as root (kept by `test/conductor/setup_session_helper_test.exs`).
- **Conductor deletes the Linux user when the Card's work ends.** Each end of a Card's work, whether its Engineer runs or not, deletes the Linux user of the Card with its home and clone, and keeps nothing for what the clone holds ([Card Lifecycle](card-lifecycle.md#5-append-only-marker-comments-and-board-sync)). Each Card's Linux user lives only while its Card works (kept by `test/laws/every_work_end_deletes_the_user_test.exs`).
- **The TechLead runs as the Linux user of Conductor.** So the TechLead can read the TechLead token. The tool policy refuses each command that names the token folder or the hook script. [card 271](https://git.dendral.net/dendral/conductor/issues/271) gives the TechLead its own Linux user. Three shortcut tags mark what waits on it: Claude Code's header option of the TechLead's `conductor` MCP server reads the token file as that user, only the rule `secret_file` keeps the TechLead from the key file that signs every token, and the TechLead reads the state of the Engineers and of the Deploy with `ps`, `tmux` and `~/conductor/*.log` directly, against [Boundary](boundary.md#the-rules) rule 10, until card 271 adds the queries `engineers` and `deploy_status` (kept by `scripts/check-shortcut-tags.sh`).
- **The Endpoint's key signs every token.** Each copy loads it from `~/conductor/secret-key-base`, mode 600, of the Linux user of Conductor, so a token holds after a start by hand and after a Deploy. Each kind of token has its own salt. No Engineer can read the file, and the tool policy refuses it to the TechLead until card 271.
- **Conductor signs its own markers with the same key.** Conductor, the TechLead and the Engineers write with one Git host account, so the account of a comment proves nothing about its writer. A session with that account can still delete a comment, and the TechLead can reach the key until card 271. "Conductor reads back only the markers that it signed" ([Card Lifecycle](card-lifecycle.md#5-append-only-marker-comments-and-board-sync)) (kept by `test/conductor/inputs/sensors/git_host/marker_reader_test.exs`).
- **The API refuses a browser.** So a web page cannot act as the Owner.
- **An Engineer token ends with its Card.** The Authenticator accepts it only while its Card is in Build or Review.
- **The Linux user and the token must agree.** A Card's Linux user sends the token of its own Card. The Linux user of Conductor sends only the TechLead token, because no Engineer runs as that user: the Authenticator refuses an Engineer token from it (kept by `test/features/conductor_273_test.exs`).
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
