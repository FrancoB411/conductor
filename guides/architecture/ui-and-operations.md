# UI and Operations

## 1. Purpose and Goals

This document explains how Displays show live state to the Owner. It also explains how Conductor deploys new versions of itself and how CI runs automated checks.

This design moves four goals forward:

- **Legibility.** Displays show the Owner active Engineers, open tasks, and epic progress on one screen.
- **Reliability.** Conductor runs new releases on a standby copy (`Blue` or `Green`) and passes a smoke test before serving traffic.
- **Velocity.** The Owner adjusts runtime Settings on the Controls page without a code deploy.
- **Reproducibility.** Automated CI checks enforce module boundaries and keep rules and code in sync.

---

## 2. Displays and the Progress Page

Displays are screens that show Events to the Owner and send the Owner's Commands to the API ([Boundary](boundary.md#the-rules) rule 7).

- **Displays load a snapshot after subscribing.** When the Owner opens a Display, the Display subscribes to the EventBus first. Next, the Display requests the current Card list from the StateKeeper. The Display drops any Event older than that snapshot so updates never arrive out of order.
- **The Progress page shows three views (`/progress`):**
  1. **Engineer lanes:** Conductor renders one **Lane card** for each active Engineer. Each Lane card shows the Card title, the Engineer status, the elapsed time, and the expected finish time.
  2. **The TechLead's to-do list:** Conductor derives a pure list of **Items** from recorded Facts. Each Item names a Card that needs the TechLead (such as an open question, a failed validation, or a failed start) and shows when the wait began.
  3. **Epic graphs:** For each open `Epic:` Card, Conductor draws a dependency graph of **Graph cards**. Each Graph card shows one status label: `Done`, `In progress`, `Ready`, `Not ready`, or `Unknown`.

---

## 3. Controls and Token Tracking

Conductor tracks token costs and lets the Owner adjust runtime limits:

- **The Owner changes Settings on the Controls page.** The Controls page sends the Owner's change of a runtime **Setting** (such as `max_running_cards` or `write_grant_max_min`) to the API as a Command. Conductor saves each Setting. Each reader reads the new value at its next pass, so Conductor does not restart.
- **The TokenCounter tracks daily usage.** The TokenCounter Sensor reads model usage logs and sums **Token use** (fresh input tokens, cache-read tokens, and output tokens) for each **Eastern day**.
- **Conductor marks incomplete history days.** At first startup, Conductor seeds past days from cached reports as **Filled days**. If log history is missing or incomplete for a date, Conductor marks that date as a **Partly counted day**.
- **The TokenCounter reads Engineer usage.** The TokenCounter Sensor reads the usage of each active Engineer and sends it to the StateKeeper as a Fact. Conductor deduplicates each record with a unique **Use ID**.

---

## 4. Blue and Green Deploys and RollBack

Conductor runs two copies on the host: **Blue** and **Green**, two worktrees of one clone in `~/conductor`. Blue answers on port 4011 and Green on 4012. One copy holds the lock and does the work ([Security and Policy](security-and-policy.md#4-the-lock)). The other copy stays idle until a **Deploy** ([ADR 0028](../../docs/decisions/0028-blue-green-deploy.md)).

```mermaid
flowchart TB
  G[Green]
  B[Blue]
  DEP{Deploy}
  ROL{RollBack}
  P{Pass}
  F{Fail}

  G-->DEP
  DEP-->B
  B-->P
  B-->F
  F-->ROL
  ROL-->G
  P-->SRV[Blue takes the lock and does the work]
```

1. **Conductor starts the new version on the standby copy.** Every minute, the working copy reads the newest master commit with `git ls-remote`. For a new commit, it builds that commit in the free copy (`Blue` or `Green`), migrates the one database of both copies, and starts the free copy as the standby.
2. **The standby runs a smoke test.** Before it may take the lock, the standby checks that it started, that its web page answers, and that it can read the Board through the GitHost Adapter. Until it holds the lock, it runs no reconcile and no Command.
3. **Conductor transfers the single-writer lock.** When the smoke test passes, the working copy stops its work (Oban lets its running jobs end), lets go of the lock, and exits. The standby takes the lock within a second, and starts the StateKeeper, Oban and the Pollers. Oban's Lifeline puts back a job that the hand-over stopped, 30 minutes later. The StateKeeper reads every Card from the database before the first reconcile.
4. **Conductor recovers from failed self-updates.** If the build or the smoke test fails, Conductor stops the standby, keeps the working copy, and writes the commit and the first 2,000 characters of the error to `~/conductor/deploy-failed`. Conductor does not deploy that commit again; the Owner deletes the file to try it again. If the new copy crashes after it takes the lock, a later Card adds **RollBack** to switch back to the previous copy.
5. **The start command starts no second copy.** `make start` says which copy works at which commit when a copy holds the lock, and starts nothing. Else it starts Blue at `origin/master`.

---

## 5. CI Checks and Code Boundaries

Before GitHost allows a merge, CI runs automated checks to protect code structure and rule parity:

- **Module boundaries (the `boundary` compiler):** The build fails on each crossing that [Boundary](boundary.md#how-conductor-keeps-the-rules) lists.
- **Style and safety rules (Credo):** Custom Credo checks block unsafe patterns, such as a permission defined outside the policy, an API action with no permission, or a GitHost call inside the loop.
- **Event publisher test:** A test fails the build when a module other than the StateKeeper publishes a Card Event ([Signal Loop and State](loop-and-state.md#5-events-decisions-and-commands)).
- **Shortcut tag validation:** CI checks every shortcut tag on every commit ([Validation and Review](validation-and-review.md#6-shortcut-tags)).
- **Rule and term parity:** Tests verify that every term in `guides/ubiquitous-language.md` matches the diagrams and that every Transition module names only CheckStep modules that exist.

---

## 6. Under the Hood

Developers working on the codebase find these parts in `lib/`, `priv/`, `credo/`, and `test/`:

- **LiveViews and Displays:** `Progress` (`lib/conductor_web/live/`) renders the Progress page (`/progress`), Lane cards, the TechLead's to-do list, and Epic graphs. `HarnessWeb.ProgressPageBuilder` builds the page. `Harness.Card.ToDoListBuilder` derives the Items. `Harness.Card.Rules.label/1` gives each Graph card its status label. `Controls` (`lib/conductor_web/live/`) manages runtime Settings, and `Conductor.Config.Settings` saves them.
- **Token tracking:** `Conductor.Inputs.Sensors.TokenCounter` is the TokenCounter of section 3. The StateKeeper records its Facts in `token_totals_by_day`.
- **Deploy:** `Conductor.Runtime.Deploy` is the boundary of the `Blue` and `Green` copies. `Deploy.Supervisor` starts the lock and the work, `Deploy.Lock` holds the lock, `Deploy.Check` reads master and runs the Deploy job, `Deploy.Standby` builds and starts the free copy, and `Deploy.Tester` runs the smoke test. `Conductor.Adapters.Shell` makes each OS call.
- **Compile-time and CI checks:** `lib/harness/boundaries.ex` defines module boundaries. Custom Credo checks live under `credo/checks/`. `test/harness/events/publisher_test.exs` guards Event publishing.
