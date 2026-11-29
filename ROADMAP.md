# Conductor Roadmap

This file is the one place for the order of Conductor's Cards. A Card holds one step; this file holds the path.
This file holds open steps only. To pick the next Card, take the first step.
A Card's pull request deletes its own step from this file. Built steps live in the closed Cards and the decision log.

Each step depends on the one before it: it builds on it, not because they conflict.

[AGENTS.md, "Where each thing lives"](AGENTS.md#where-each-thing-lives) tells you where the Cards, the guides and the decision log are.
When a decision changes a step or adds one, update this file in the same pull request.

## The order rule

Conductor serves four goals: speed, fewer bugs, legibility and reproducibility. Speed comes first.
Speed gives spare bandwidth, and that bandwidth lets one Card in four always serve one of the other three goals.

## The path

- **The reconcile runs:** Conductor runs with `BOARD_POLLER_ENABLED=true`, `GITEA_URL`, `GITEA_TOKEN`, `GITEA_REVIEWER_TOKEN`,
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
- **The Engineer starts with no dialog:** Conductor marks the Engineer folder as trusted in Claude Code's settings before each start,
  so a new Engineer does not wait on the trust dialog ([conductor#27](http://127.0.0.1:3000/dendral/conductor/issues/27), open).
  The starts of conductor#19 and conductor#31 each waited on that dialog until it was answered by hand, so every new Card costs a hand step until this ships.
- **Conductor and the harness move to the workstation:** the Owner sets up Tailscale on the workstation and the laptop, so the Owner reaches
  the workstation from any network, and the Engineers run their tests in parallel on the faster machine. Conductor itself needs no inbound access:
  the Poller only calls Gitea. The move uses the start command of conductor#31. The harness moves with Conductor, so both run on one machine.
  The TechLead stops the laptop copy when the workstation copy starts, so one copy only runs the reconcile. A new decision record
  replaces ADR 0007 and names the workstation as the home of Conductor and the harness. No Card yet.
- **Storage:** the StateKeeper saves its Facts (ADR 0003, shortcut), so a restart of Conductor forgets no walk.
  It comes before Deploy: it gives most of what Blue and Green give, at a smaller cost. No Card yet.
- **Deploy:** the Blue and Green copies, the smoke test and RollBack (ui-and-operations.md, section 4). Each merge to master
  goes live with no gap and no restart by hand, as the harness does today. No Card yet.
- **Every prompt in one folder:** each prompt that Conductor sends is one file in `priv/prompts/` (ADR 0008), so the Owner edits it in one place
  and two prompt changes never touch the same file ([conductor#34](http://127.0.0.1:3000/dendral/conductor/issues/34), open). It comes before the step back,
  which changes the first prompt.
- **The step back:** when CI fails on a second commit of a Card's pull request, Conductor clears the Engineer's session and gives it
  its first prompt again, so it reads AGENTS.md and the Card with a fresh mind ([conductor#33](http://127.0.0.1:3000/dendral/conductor/issues/33), open).
  It comes after Storage, so a restart does not forget the count of failed commits.
- **Card 6b, the automatic merge:** the `Reversible` Check, so a Card with `flag/irreversible` waits for the Owner before it merges,
  and the label scope names (`type/`, `flag/`) before any Check reads a label. Conductor merges a green, revertible Card (ADR 0005, item 7). No Card yet.
- **Card 7, the API with the Authenticator:** the door. Roles and Engineer hooks reach Conductor through it, and the Authenticator proves who each one is.
  The Authorizer of Card 3 stays the gate. Webhooks replace the 10 s reconcile here (ADR 0005, decision 4). No Card yet.
- **Card 7.1, the tool policy:** which commands the TechLead and an Engineer may run, which tool replaces a refused one, and the Owner's override
  ([conductor#11](http://127.0.0.1:3000/dendral/conductor/issues/11), open).
- **Card 8, the EngineerState Sensor:** the Engineer's Claude Code hooks reach the API as webhooks and become Facts, so Conductor knows working from idle. No Card yet.
- **Card 8.1, the design reminder:** each time an Engineer takes WIP off, Conductor reminds it to bring the Card, the design doc and the decision log up to date
  ([conductor#13](http://127.0.0.1:3000/dendral/conductor/issues/13), open, a stub).
- **Card 9, the lane view:** a LiveView page that shows, for each Card, what it does now and since when. The server sends the activity and its start time;
  the browser counts the timer. Each change of activity is recorded with its time. No history display yet. No Card yet.
- **After:** the check lists per type label (`priv/.../profiles/<label>.yaml`), with the first judgment check (the code review or the design review);
  then real checks, one at a time.

## Not placed yet

The guides and the decision log name these later Cards. Each gets a place on the path when its Card is filed.

- The Engineer Commands for one Card: stop, restart, swap the model, swap the harness and reset the connections of one Engineer.
  The other Engineers keep running. The harness has stop and start today (`stop-engineer`, `start-card`).
- The Fingerprinter Card: replaces the merge fingerprint of the newest commit (ADR 0003, shortcut).
- `SpecValid` and `NoBlockers`, the missing CheckSteps of DraftToBuild (card-lifecycle.md).
- The `Building` label goes when an Engineer stops, and the Owner's withdraw to Draft (ADR 0005, Consequences).
- An Engineer limit and its queue (card-lifecycle.md, "Which Card gets an Engineer").
- `mix_unused` fails the build, after the Owner and the TechLead read the hints that remain (ADR 0006).
- The Controls page for runtime Settings (ui-and-operations.md).
