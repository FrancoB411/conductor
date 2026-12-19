# Boundary

## Purpose and Goals

> "The more exceptions to the rule we have, the more ... we didn't draw the line through the data." (the Owner, 2026-11-03)

This guide explains the single Boundary of Conductor: the only ways into Conductor and the only ways out of Conductor. Actors send every Command, query, and Fact across the Boundary at one known place. Because Actors send every Command, query, and Fact through that place, Conductor checks, records, and replays each one.

This design moves three goals forward:

- **Reliability.** The Authenticator proves who sent every Command, query and webhook, the Authorizer authorizes every Command, and the StateKeeper records every Fact. No code bypasses these Actors.
- **Legibility.** A reader finds every way into Conductor at the API and the pull Sensors (a push Sensor sits behind the API), and every way out in the Commands. A reader needs to search no other place.
- **Reproducibility.** The StateKeeper derives each Card from the Facts that Sensors send across the Boundary. The StateKeeper calculates the same Stage from the same Facts after any restart or Deploy.

The [decision log](../../docs/decisions/README.md) holds why each rule of this guide is as it is.

(checked by review: a way into or out of Conductor that skips the API, a pull Sensor or a Command)

---

## Why One Boundary

Conductor acts for the roles on the OutsideWorld. Each time code goes around the Boundary, Conductor loses one guarantee:

- **The Authenticator does not see a direct call.** A script or `mix` task that calls an internal module directly runs with no proven caller and no role check.
- **The StateKeeper misses a Fact.** When no Sensor reports a change, the StateKeeper keeps an old Stage. The CommandPicker then selects Commands from that stale Stage.
- **Conductor runs a Command twice, or misses the run.** When code changes the OutsideWorld without ObanUniqueJob, ObanUniqueJob neither drops duplicate runs nor records the run ([Signal Loop and State](loop-and-state.md#5-events-checks-and-commands)).
- **Tests pass while live code fails.** When Engineers test one code path, those tests verify nothing about a second path.

When more than one module writes to storage, operators cannot trace which module wrote a value, and readers cannot separate external Facts from internal state. On Sun 2026-11-22, the architecture audit found ten Facts that came from Conductor's own database writes (a state leak). With one writer, one module owns every table, and that module declares the table's size limit and remover (see [Capacity](capacity.md)).

---

## The Rules

1. Every action that needs authentication enters through the API: a Command or a query from a role, or a webhook.
2. In the API, the Authenticator proves who sent each Command, query or webhook before Conductor takes it. Each Command and query asks the Authorizer with the account's scope ([Security and Policy](security-and-policy.md#2-authentication-and-authorization)).
3. Sensors bring every Fact from the OutsideWorld into Conductor. A Sensor that receives pushed data sits behind the API, which hands it each webhook after the Authenticator proves who sent it.
4. Only a Sensor reads the OutsideWorld. A pull Sensor reads through an outbound Adapter and changes nothing.
5. Only ObanUniqueJob changes the OutsideWorld by running a Command. The CommandPicker selects the Command, and ObanUniqueJob runs it through an outbound adapter.
6. The StateKeeper records every Fact and answers every query. The StateKeeper changes nothing in the OutsideWorld.
7. The API sends each reply back on the caller's connection. The Displays receive each Event from the EventBus, and send the Owner's Commands through the API. (kept by `test/conductor_web/live/controls_live_test.exs` and `test/architecture/pages_call_no_state_keeper_test.exs`)
8. Only the Clock Sensor reads the system clock, and every other module of Conductor gets the time from the Clock.
9. The core (`Conductor.Core`) calls no adapter, no Sensor, and no shell command.
10. External code reaches Conductor only through the API. The Owner, the TechLead, and external tools use no remote shell, no RPC, and no direct reads of Conductor files or database.
11. Only the StateKeeper and Oban call `Repo`, and Oban accesses only its own jobs table. Every other module reads stored data by sending a query to the StateKeeper (kept by `test/architecture/only_state_keeper_stores_test.exs`).
12. Each Actor exposes one public function for each action, and that function has one implementation. Other modules call only that public function.
13. Only the StateKeeper calls a Check, and a Check answers only to the StateKeeper. A Check calls no module.

---

## How Conductor Keeps the Rules

Automated checks and system settings enforce each rule:

- **Module calls (rules 1, 4, 5, and 9).** The `boundary` compiler fails the build when a module calls past its Boundary. The core exports only the modules that the API, Sensors, and Command modules need.
- **Who may call whom (rules 3, 6, 7, and 13).** The `boundary` compiler fails the build when a page calls anything but the API and the Runtime (rule 7). A sub-boundary holds each of these parts, declared by the Card that builds it: the push Sensors, which only the API may call (rule 3); the StateKeeper, which may not call Commands or Adapters (rule 6); and the Checks, which only the StateKeeper may call and which call no module (rule 13). The Controls page gets each Event from the EventBus and reads through the controls query (rule 7, kept by `test/conductor_web/live/controls_live_test.exs`). The Runtime exports the StateKeeper and the EventBus together, so a test fails the build when a page names the StateKeeper in code (rule 7, kept by `test/architecture/pages_call_no_state_keeper_test.exs`).
- **Messages and dynamic calls (rules 1, 5, and 6).** Credo fails the build when a module sends a message directly to another module's process. A module sends a message only to its own process or to a named process on the allowlist of `.credo.exs` (kept by `test/credo/checks/no_message_to_other_process_test.exs`). The list is empty: a Card that needs a named process adds its module in its own pull request, so the review sees it ([conductor#124](https://git.dendral.net/dendral/conductor/issues/124)). Credo also fails the build when a module uses `apply/3` or builds a module name at run time.
- **The Commands read the Facts (rule 4).** StartEngineer, RestartEngineer, FreshStart, NotifyEngineer, ReviewCode, FindShortcuts and TellEngineer read no Card, milestone or status from the GitHost: the CommandPicker and the API put the Card text and the Epic from the Facts into each job ([conductor#526](https://git.dendral.net/dendral/conductor/issues/526)). The test of each Command gives the fake GitHost a newer Card, an Epic and a red status, and fails on a read of any (kept by `test/conductor/commands/start_engineer_test.exs`, `restart_engineer_test.exs`, `fresh_start_test.exs`, `notify_engineer_test.exs`, `review_code_test.exs`, `find_shortcuts_test.exs` and `tell_engineer_test.exs`)
- **Time (rule 8).** Credo fails the build when any module outside the Clock Sensor reads the system clock (`harness#483`), sets the StateKeeper's time with `StateKeeper.update_time/1` or builds a `Clock` Fact, and when any function takes the time as a `:now` option (conductor#209).
- **The MCP route (rules 1 and 2).** A session's AI Coding Tool sends each Command and query as an MCP tool to `/api/mcp`. Each call passes the Authenticator and asks the Authorizer, as each other route does (kept by `test/features/conductor_311_test.exs`).
- **The proof of the caller (rule 2).** The Authenticator refuses an Engineer token that the Linux user of Conductor sends, because each Engineer runs as its Card's Linux user (kept by `test/features/conductor_273_test.exs`).
- **The scope first (rule 2).** Credo fails the build at each Command or query whose first argument is not a scope. The check fails the build from its first day, because no Command or query existed to change.
- **One implementation (rule 12).** The `boundary` compiler fails the build when a module calls a function that an Actor does not export. The audit finds a second implementation inside one Actor.
- **One writer of the storage (rule 11).** The `boundary` compiler fails the build when any module other than the StateKeeper and Oban calls `Repo`. Displays update stored data only by sending a Command through the API.
- **Outside code (rule 10).** The operating system restricts Conductor state files and database to the Conductor Linux user (see `ARCHITECTURE.md`, section 4.4). Conductor runs with no Erlang distribution, so external tools cannot connect over a remote shell or RPC: `rel/env.sh.eex` turns distribution off in the release that each copy runs. (kept by `test/release/no_distribution_test.exs`)

Engineers add each new rule check in one of two ways ([Changing Code](changing-code.md#choosing-the-check-tool-at-the-boundary)). In one pull request, the rule fails the build at once on every crossing. When the change needs two Cards, the rule warns on each crossing first, and fails the build after the Contract Card.