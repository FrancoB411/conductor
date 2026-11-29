# Conductor Roadmap

This file is the one place for the order of Conductor's Cards. A Card holds one step; this file holds the path.
To pick the next Card, take the first unticked step. A step is ticked when its Card is closed with its pull request merged.

Each step depends on the one before it: it builds on it, not because they conflict.

Links: the [design guides](guides/architecture/) say what Conductor becomes, and the [decision log](docs/decisions/) says why each step changed.
When a decision changes a step or adds one, update this file in the same pull request.

## The order rule

Conductor serves four goals: speed, fewer bugs, legibility and reproducibility. Speed comes first.
Speed gives spare bandwidth, and that bandwidth lets one Card in four always serve one of the other three goals.

## The path

- [x] **Before:** `make new-app NAME=conductor` makes the app from `dendral/app-template`
  ([PR 1](http://127.0.0.1:3000/dendral/conductor/pulls/1), merged).
- [x] **The design moves in:** the guides move from the harness into Conductor
  ([PR 3](http://127.0.0.1:3000/dendral/conductor/pulls/3), merged).
- [x] **Card 1, the boundaries:** the boundary map and the no-exceptions check
  ([conductor#2](http://127.0.0.1:3000/dendral/conductor/issues/2), merged).
- [x] **The decision log:** `docs/decisions/` ([conductor#6](http://127.0.0.1:3000/dendral/conductor/issues/6), merged).
- [x] **The terms:** Account, Role and Scope in one place ([conductor#8](http://127.0.0.1:3000/dendral/conductor/issues/8), merged).
- [x] **Card 2, the design checks:** stricter Credo, and the custom checks: Core is pure, only the StateKeeper calls `Repo`,
  only the Clock reads time, no compile loop ([conductor#5](http://127.0.0.1:3000/dendral/conductor/issues/5), merged).
- [x] **Card 3, Scopes:** every Command and Query takes a `%Scope{}` first and asks the Authorizer, which denies by default
  ([conductor#12](http://127.0.0.1:3000/dendral/conductor/issues/12), merged; [ADR 0002](docs/decisions/0002-scopes-and-authorizer.md)).
- [x] **Card 4, the walking skeleton:** a fake Card moves from Draft to Done through every part of the loop, in one test
  ([conductor#15](http://127.0.0.1:3000/dendral/conductor/issues/15), merged; [ADR 0003](docs/decisions/0003-walking-skeleton-loop.md)).
- [x] **Card 5, the Gitea Adapter:** the real Gitea in place of the test GitHost, for the Cards of the `Conductor` project only
  ([conductor#17](http://127.0.0.1:3000/dendral/conductor/issues/17), merged; [ADR 0004](docs/decisions/0004-gitea-adapter.md)).
- [x] **Card 6a, the Poller and the board reconcile:** the Owner's drag into Build starts an Engineer; green CI moves the Card to Review;
  the merge moves it to Done ([conductor#20](http://127.0.0.1:3000/dendral/conductor/issues/20), merged; [ADR 0005](docs/decisions/0005-engineer-start.md)).
- [x] **The code-simple checks:** the build fails on copied code and on a module with too many dependencies, and hints at code that nothing calls
  ([conductor#23](http://127.0.0.1:3000/dendral/conductor/issues/23), merged; [ADR 0006](docs/decisions/0006-code-simple-checks.md)).
- [ ] **The reconcile runs:** Conductor runs with `BOARD_POLLER_ENABLED=true`, `GITEA_URL`, `GITEA_TOKEN`, `GITEA_REVIEWER_TOKEN`,
  and `tmux`, `git` and `claude` where it runs (ADR 0004 and ADR 0005, Consequences). Card 6a is built, but no copy of Conductor runs it yet,
  so the next Card still needs a hand start. One copy only runs the reconcile at a time: the guard of ADR 0005 is a local `tmux` session.
  No Card yet. Since Sun 2026-11-29 10:46 AM EST, the TechLead's own copy runs it on the laptop, with the Engineer folder set by hand
  ([ADR 0007](docs/decisions/0007-temporary-tech-lead-copy-runs-the-poller.md), temporary).
  The reviewer token: the harness already holds the reviewer's merge token as `harness_gitea_reviewer_token`, but Conductor reads only
  `GITEA_REVIEWER_TOKEN`, so the Engineer of conductor#19 stopped until the TechLead gave it the token by hand (Sun 2026-11-29 11:19 AM EST).
  This step makes `config/runtime.exs` read `harness_gitea_reviewer_token` when `GITEA_REVIEWER_TOKEN` is not set, so no Engineer waits on it.
  The step's Card gives Conductor its own start command. The command starts or restarts Conductor alone, with no restart of the workspace.
  The Engineers keep running, because each runs in its own `tmux` session. So the Owner keeps what the harness can do today:
  swap the harness, swap the model and reset the connections, each with no restart of the workspace. No Card yet.
- [ ] **Conductor and the harness move to the workstation:** the Owner sets up Tailscale on the workstation and the laptop, so the Owner reaches
  the workstation from any network, and the Engineers run their tests in parallel on the faster machine. Conductor itself needs no inbound access:
  the Poller only calls Gitea. The move uses the start command of the step before. The harness moves with Conductor, so both run on one machine.
  The TechLead stops the laptop copy when the workstation copy starts, so one copy only runs the reconcile. A new decision record
  replaces ADR 0007 and names the workstation as the home of Conductor and the harness. No Card yet.
- [ ] **The Engineer starts with no dialog:** Conductor marks the Engineer folder as trusted in Claude Code's settings before each start,
  so a new Engineer does not wait on the trust dialog ([conductor#27](http://127.0.0.1:3000/dendral/conductor/issues/27), open).
  The first start, of conductor#19, waited on that dialog until the TechLead answered it by hand.
- [ ] **Card 6a.1, the merge proven against the real Gitea:** one merge at the checked commit, one refused at a newer commit
  ([conductor#19](http://127.0.0.1:3000/dendral/conductor/issues/19), open). The first Card that the reconcile starts, so it also tests Card 6a.
- [ ] **Card 6b, the automatic merge:** the `Reversible` Check, so a Card with `flag/irreversible` waits for the Owner before it merges,
  and the label scope names (`type/`, `flag/`) before any Check reads a label. Conductor merges a green, revertible Card (ADR 0005, item 7). No Card yet.
- [ ] **Card 7, the API with the Authenticator:** the door. Roles and Engineer hooks reach Conductor through it, and the Authenticator proves who each one is.
  The Authorizer of Card 3 stays the gate. Webhooks replace the 10 s reconcile here (ADR 0005, decision 4). No Card yet.
- [ ] **Card 7.1, the tool policy:** which commands the TechLead and an Engineer may run, which tool replaces a refused one, and the Owner's override
  ([conductor#11](http://127.0.0.1:3000/dendral/conductor/issues/11), open).
- [ ] **Card 8, the EngineerState Sensor:** the Engineer's Claude Code hooks reach the API as webhooks and become Facts, so Conductor knows working from idle. No Card yet.
- [ ] **Card 8.1, the design reminder:** each time an Engineer takes WIP off, Conductor reminds it to bring the Card, the design doc and the decision log up to date
  ([conductor#13](http://127.0.0.1:3000/dendral/conductor/issues/13), open, a stub).
- [ ] **Card 9, the lane view:** a LiveView page that shows, for each Card, what it does now and since when. The server sends the activity and its start time;
  the browser counts the timer. Each change of activity is recorded with its time. No history display yet. No Card yet.
- [ ] **After:** the check lists per type label (`priv/.../profiles/<label>.yaml`), with the first judgment check (the code review or the design review);
  then real checks, one at a time.

## Not placed yet

The guides and the decision log name these later Cards. Each gets a place on the path when its Card is filed.

- The Engineer Commands for one Card: stop, restart, swap the model, swap the harness and reset the connections of one Engineer.
  The other Engineers keep running. The harness has stop and start today (`stop-engineer`, `start-card`).
- The Storage Card: the StateKeeper saves its Facts (ADR 0003, shortcut). Until then, a restart forgets every walk.
  This Card comes before Deploy: it gives most of what Blue and Green give, at a smaller cost.
- The Fingerprinter Card: replaces the merge fingerprint of the newest commit (ADR 0003, shortcut).
- `SpecValid` and `NoBlockers`, the missing CheckSteps of DraftToBuild (card-lifecycle.md).
- The `Building` label goes when an Engineer stops, and the Owner's withdraw to Draft (ADR 0005, Consequences).
- An Engineer limit and its queue (card-lifecycle.md, "Which Card gets an Engineer").
- `mix_unused` fails the build, after the Owner and the TechLead read the hints that remain (ADR 0006).
- Deploy: the Blue and Green copies, the smoke test and RollBack (ui-and-operations.md, section 4).
- The Controls page for runtime Settings (ui-and-operations.md).
