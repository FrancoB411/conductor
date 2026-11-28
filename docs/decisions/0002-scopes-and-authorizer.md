# 0002: Every Command and Query Takes a Scope First and Asks a LetMe Policy

**Date:** Sat 2026-11-28

## Context

Every Command and Query must know who acts, and one policy must answer whether that actor may act
(`guides/architecture/security-and-policy.md`, section 2).
Before `dendral/conductor#12`, `Conductor.Authorizer` was an empty boundary, no Scope existed, and no check enforced the rule.
No Command and no Query existed yet. Card 4 (the loop) adds the first Commands.
If the Scope and the check come first, every Command is born with them. If they come later, each Command must change, which is the migration that the harness faces.

The Owner decided, in the tech lead chat, on Phoenix 1.8 Scopes, LetMe for the rules, and a Credo check that every Command and Query takes `%Scope{}` first.

## Decision

1. **A Scope struct.** `Conductor.Scope` holds the Account and its Role (`:owner`, `:tech_lead` or `:engineer`).
   `for_account/2` builds the Scope of an Account. `system/0` builds the system Scope: the Role `:system` and no Account. The CommandPicker acts with it.
   The Scope is its own top-level boundary. It calls nothing in Conductor, and every group that may ask the Authorizer lists it in its deps.
2. **The Scope is the first argument.** Every public function of a Command or a Query takes a `%Conductor.Scope{}` first.
   `use Conductor.Command` and `use Conductor.Query` mark the modules. They add nothing else.
3. **One LetMe policy answers.** `Conductor.Authorizer.authorize(%Scope{}, action, object \\ nil)` answers `:ok` or `{:error, :unauthorized}`.
   It asks the LetMe policy `Conductor.Authorizer.Policy`. It denies by default: an action that the policy does not name is refused for every Role, and LetMe refuses an action that no `allow` of its rule allows.
   The policy starts with one rule: the Owner may do every action. Its one action, `:noop`, exists only so that the Owner rule and the deny can be tested. Card 4 adds the real actions and removes `:noop`.
4. **A Credo check fails the build from the start.** `Conductor.Check.ScopeFirst` (`credo/checks/scope_first.ex`) fails `mix credo --strict` at each public function (`def` or `defdelegate`) of a marked module whose first argument is not a `%Scope{}` pattern. The issue names the module, the function and the line.
   The guide's "warning first" step (`guides/architecture/changing-code.md`) is for a rule that existing code breaks. No Command existed, so nothing needed migration.

### How the code differs from the card text

- **The LetMe policy is a separate module.** The card put `use LetMe.Policy` in `Conductor.Authorizer` itself.
  LetMe 3.0 generates `authorize/2`, `authorize/3` and `authorize/4` with the action first (`authorize(action, subject, object, opts)`).
  These clash with the Scope-first `authorize/3` of the card. So the policy is `Conductor.Authorizer.Policy`, inside the Authorizer boundary, and `Conductor.Authorizer` holds the one public function.
- **The action names map to LetMe rule names.** LetMe names each rule `<object>_<action>`. The policy holds one object, `:conductor`, and the Authorizer maps each action (`:noop`) to its rule (`:conductor_noop`) at compile time. An action outside the map is refused before LetMe runs.
- **The markers are exported by the root boundary.** `Conductor.Command` and `Conductor.Query` are in the root boundary `Conductor`, beside `Boundaries.Declare`, so every group uses them through its `{Conductor, :compile}` dep. The card's "`boundaries.ex` exports it" meant the Scope; the Scope is its own top-level boundary, so no other boundary exports it.

## Alternatives Weighed

- **The API alone authorizes.** The API checks each request and the Commands trust their caller.
  Rejected: the CommandPicker runs Commands with no request, so those Commands would run with no check, and a Command called by another path would skip the check.
- **A Role argument with no struct.** Each Command and Query takes the Role atom first.
  Rejected: a rule such as "an Engineer changes only its own Card" needs the Account too, and a later field (a grant, a session) would change every signature. The struct grows with no signature change.
- **A check that warns first.** Add the Credo check as a warning, and make it fail the build later.
  Rejected: no Command or Query existed, so no code needed time to change. A warning lets the first Commands merge with no Scope.
- **LetMe's own `authorize/4` as the public function.** Callers call the policy with the action first.
  Rejected: the Scope would not be the first argument of the one call that every Command and Query makes, and callers would name LetMe rule names.

## Consequences

- Every Command and Query of Card 4 is born with its Scope and its call to the Authorizer. No migration later.
- A Command or Query with no Scope first cannot merge: `mix credo --strict` fails in `mix precommit` and in CI.
- An action that the policy does not name is refused for every Role, also for the Owner. Each new Command adds its action to the policy.
- The system Scope gets no rule yet. Until Card 4 gives it the actions of the CommandPicker, the Authorizer refuses it everything.
- The Authenticator, which builds the Scope from a request, is not built. Its card calls `Conductor.Scope.for_account/2`.
- The action map keys on the action alone (a `shortcut:` tag in `lib/conductor/authorizer.ex`). A second LetMe object must key it by object and action.
