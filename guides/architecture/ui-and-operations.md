# UI and Operations

## 1. Purpose and Goals

> "A card we can't see or monitor is just waste." (the Owner, 2026-10-20)

This document explains how Displays show live state to the Owner. It also explains how Conductor deploys new versions of itself and how CI runs automated checks.

This design moves four goals forward:

- **Legibility.** The Progress page shows the Owner the active Engineers, the to-do lists, the burn-down and the Performance measures on one screen.
- **Reliability.** Conductor runs new releases on a standby copy (`Blue` or `Green`) and passes a smoke test before serving traffic.
- **Speed.** The Owner adjusts runtime Settings on the Controls page without a code deploy.
- **Reproducibility.** Automated CI checks enforce module boundaries and keep rules and code in sync.

The [decision log](../../docs/decisions/README.md) holds why each rule of this guide is as it is.

---

## 2. Displays and the Progress Page

Displays are screens that show Events to the Owner and send the Owner's Commands to the API ([Boundary](boundary.md#the-rules) rule 7).

- **Displays load a snapshot after subscribing.** When the Owner opens a Display, the Display subscribes to the EventBus first. Next, the Display loads its snapshot through the queries. At each Event, such as a `StopChanged` Event, it loads the snapshot again, so the Owner sees the new state with no reload.
- **Each fact has one query.** A Display reads each fact through the one query of that fact (`lib/conductor/inputs/api/queries/`) and computes no fact itself. (kept by review: no test reads whether a second path exists)
- **The Progress page (`/progress`) shows what each Card does.** Its look is the approved screen `test/visual/designs/progress.html`. It shows five panels:
  1. **The Owner's to-do list:** the Delays, the oldest first. The Owner's to-do list holds only Delays, and each unreachable Sensor and each Wait that the TechLead did not see in time. (kept by `test/features/conductor_182_test.exs`) The page shows each item of no Card with its words and its text, such as a failed Deploy that the TechLead did not see in time, and never crashes on one ([conductor#358](http://127.0.0.1:3000/dendral/conductor/issues/358)) (kept by `test/features/conductor_358_test.exs`).
  2. **The TechLead's to-do list:** the Waits under their Time budget, each with its time left.
  3. **Engineer lanes:** one **Lane card** for each Card in Build or Review whose Engineer runs. Each Lane card shows the Card, its title, its state (the words of the Cause of its open Stop, or "Working"), its time in that state and the newest line of its Action log. The time counts from the start of the open Stop; with no open Stop, from the end of the last Stop, or from the Engineer's last change of state. The browser counts the time up between two updates.
  4. **The Burn-down, next to the roadmap graph:** the count of the Cards of the roadmap milestone, closed and open, one row for each UTC day ([Capacity](capacity.md#the-burn-down)). The roadmap graph puts each open Card of the milestone in one of three groups: ready for Build, waits on one Card, and waits on two or more.
  5. **The Performance measures:** the nine measures with their goal and their line over the last 4 weeks. A measure with no data shows "not measured".
- **Card state lives in Conductor, not in Board labels.** Conductor writes no `Now:` label and no `Delay` label on a Card. A Delay alerts the Owner with one message through the Activepieces flow, and the Progress page shows it until the Stop ends. (kept by `test/features/conductor_182_test.exs`)
- **The Progress page is local only.** Conductor listens on 127.0.0.1, so only a user of the workstation opens the page. The page needs no login and sends no Command: it reads as the Owner.
- **The start page at `/` links to each page of Conductor.** It links to the Progress page, the Controls page and the Docs, over the motion of the landing hero. `make start` opens it in the Owner's browser when Conductor answers (`Conductor.Start.Browser`), so the Owner needs no path ([conductor#363](http://127.0.0.1:3000/dendral/conductor/issues/363)) (kept by `test/features/conductor_363_test.exs`).
- **The side menu of each page links to Progress, Controls and the Docs.** The Card of the public board adds the Board link when the board exists (kept by `test/features/conductor_363_test.exs`).
- **The side menu loads closed, except after a press on a big card of the start page.** Where the menu lies over the page, on the start page at each width and on each page below 1024 px, it loads closed and nothing of it moves at load. The side-panel icon of the top bar, next to the theme switch, slides it in from the left. A big card of the start page links to its page with `?menu=open`, and the page loads with the menu already open, with no slide-in. On a wide screen the Progress and Controls pages show the menu as an open column (kept by `test/features/conductor_363_test.exs`, which runs `test/visual/start_menu.spec.mjs` in a real browser).
- **The Docs open in a new browser tab.** Each link to the Docs, the big Docs card of the start page and the Docs link of the side menu, has `target="_blank"` with `rel="noopener"`, as the Docs have no link back to Conductor (kept by `test/features/conductor_363_test.exs` and `test/architecture/each_link_loads_a_page_test.exs`).
- **Each link of a page loads a page.** A page links to no path that Conductor does not serve (kept by `test/features/conductor_363_test.exs` and `test/architecture/each_link_loads_a_page_test.exs`). The Docs too: `index.html` leads to the README page, and each link of that page to another Docs page loads. ExDoc names the page of an extra by the base name of its file, so each extra of `mix.exs` has its own page name, and the README of `guides/` takes `guides.html` ([conductor#372](http://127.0.0.1:3000/dendral/conductor/issues/372)) (kept by `test/features/conductor_372_test.exs`). The icon links too: in prod each page links the digested name of each icon file, such as `/icon-<digest>.svg?vsn=d`, and Conductor serves that name ([conductor#377](http://127.0.0.1:3000/dendral/conductor/issues/377)) (kept by `test/features/conductor_377_test.exs`). The public site too: each link of its landing page to a path of the site loads, and each Docs link opens `/docs/`, the README page, in a new tab ([conductor#375](http://127.0.0.1:3000/dendral/conductor/issues/375)) (kept by `test/features/conductor_375_test.exs`).
- **Each page leads back to the start page.** The Conductor logo of the top bar of each page leads to `/`, so the Owner always has a way back to the Progress and Controls pages (kept by `test/features/conductor_363_test.exs` and `test/architecture/each_link_loads_a_page_test.exs`).
- **Conductor serves the Docs of its own commit at `/docs`.** The build of each Deploy runs `mix docs`, which writes the Docs of the commit to `priv/static/docs`, and the release serves that folder. `/docs` and `/docs/` lead to `/docs/index.html` (kept by `test/conductor/runtime/deploy/docs_test.exs` and `test/conductor_web/controllers/page_controller_test.exs`).
- **The landing page tells each visitor what Conductor does.** Its look is the approved screen of [`test/visual/designs/`](../../test/visual/designs/README.md). The app shows it at `/landing`, and the public site of conductor.dendral.net shows the same page. Its "View source" buttons open the GitHub repo of Conductor, the one config value `:github_url`, and its "Read the docs" buttons open the Docs, each in a new tab ([conductor#375](http://127.0.0.1:3000/dendral/conductor/issues/375)) (kept by `test/features/conductor_375_test.exs` and `test/conductor_web/controllers/landing_links_test.exs`).
- **The repo builds the public site from the app's own template and Docs.** `mix site.build` writes the landing page, its static files and the Docs at `docs/` into one folder, so a change of the landing page or of the Docs needs no second copy. `site/Dockerfile` runs it and puts the folder into nginx; the moduledoc of `Mix.Tasks.Site.Build` says how to build and preview the site. The built page matches the approved baselines of the landing page, and it breaks no rule of the site's content security policy, the one of the app's pages (kept by `test/features/conductor_375_test.exs`).
- **The public site holds static files only.** nginx serves the built folder with `site/nginx.conf`: no proxy, no API and no route to Conductor, so an unknown path such as `/progress` answers 404 (Dendral-Platform `terraform/conductor-landing/README.md`) (kept by `test/architecture/site_static_only_test.exs` and `test/features/conductor_375_test.exs`).
- **Each page has the theme switch and starts in the system theme.** The top bar and the landing page's header hold the one theme switch, `theme_switch/1`. A visitor who chose no theme sees the theme of their system, light or dark, and a press of the switch saves the visitor's choice ([conductor#364](http://127.0.0.1:3000/dendral/conductor/issues/364)) (kept by `test/features/conductor_364_test.exs`).
- **A page loads only files that Conductor serves.** The content security policy of the browser pipeline is `default-src 'self'`, so a page names no file of another site and holds no inline script or style. (kept by `test/features/conductor_46_test.exs`)
- **Each page links the Conductor favicon.** The root layout links the green wing of conductor.dendral.net, so the browser tab of each page shows it. One SVG holds the dark icon and its light version, and the browser picks the version by its color scheme; Firefox ignores the `media` attribute of an icon link, so two files would fail it. A 32x32 `favicon.ico` serves a browser with no SVG icons, and `apple-touch-icon.png` serves iOS ([conductor#370](http://127.0.0.1:3000/dendral/conductor/issues/370)) (kept by `test/features/conductor_370_test.exs`).
- **Nothing flashes while the landing page loads.** The first paint already has the theme, its colors and its font, or it shows only the Conductor wing mark in the middle of the screen until the fonts and the hero picture are ready. (kept by `test/visual/landing.spec.mjs`)
- **The motion of a page stops when the browser asks for reduced motion.** (kept by `test/visual/landing.spec.mjs`)
- **A page uses Tailwind classes and daisyUI components, with no `@apply`.** (kept by review: no test reads the intent of a class list)
- **A time for a person shows in the Owner's time zone.** The Delay email to the Owner and the TechLead's to-do list show a time such as `2026-12-07 9:30 PM EST`, never UTC, because the Owner decides by the clock on the wall. The zone is `owner_time_zone` in `config/config.exs`, `America/New_York` at the start, so another owner sets their own. Stored times, fingerprints and the measures keep UTC ([conductor#343](http://127.0.0.1:3000/dendral/conductor/issues/343)) (kept by `test/architecture/times_for_people_in_owner_zone_test.exs` and `test/features/conductor_343_test.exs`).
- **Conductor types the TechLead's to-do list as one prompt that the Owner reads at a glance.** The Owner watches the TechLead's session, also on the phone. So the prompt starts with `TODO LIST`, the fingerprint and the time, each on its own line. Each item is a numbered block: its Card, its Cause and its time left on one line, and its text below. A blank line comes between the items ([conductor#329](http://127.0.0.1:3000/dendral/conductor/issues/329)) (kept by `test/features/conductor_329_test.exs`). The AI Session Adapter pastes a prompt of several lines as one bracketed paste, because a typed line break sends the prompt early. The TechLead's hooks read the fingerprint on the line after `TODO LIST`, so Conductor records which list the TechLead read ([conductor#275](http://127.0.0.1:3000/dendral/conductor/issues/275)) (kept by `test/features/conductor_329_test.exs`).

---

## 3. Controls and Token Tracking

Conductor tracks token costs and lets the Owner adjust runtime limits:

- **The Owner changes Settings through the API, and the Controls page shows them.** The Owner sends the change of a runtime **Setting** (such as `max_running_cards`) to the API as the Command `set_setting`. From the phone, the Owner writes one line in the TechLead chat, such as "set max_running_cards to 5", and the TechLead saves that one value with the tool `set_setting` on the Owner's grant ([Tool Policy](tool-policy.md#4-the-owners-override), [conductor#336](http://127.0.0.1:3000/dendral/conductor/issues/336)). The grant line is the only path from the phone until the web app proves the Owner. Conductor saves each Setting. Each reader reads the saved value at its next pass, so Conductor does not restart, and the value stays after a restart (kept by `test/conductor/runtime/settings_test.exs` and `test/features/conductor_336_test.exs`). The Controls page (`/controls`) shows each Setting, how many Engineers run and how many Cards wait, the change failure rate and the last move of the Engineer limit. It is read only, as the Owner chose on 2026-12-07: it shows the panels of the approved design without its form, and the API refuses a browser ([Security and Policy](security-and-policy.md#3-engineer-isolation-and-tokens)). Its visual test, `test/visual/controls.spec.mjs`, keeps the look of each of its states ([conductor#203](http://127.0.0.1:3000/dendral/conductor/issues/203)).
- **The Engineer limit makes a Card wait its turn.** The Setting `max_running_cards` sets how many Engineers run at one time. A Card in Build waits its turn in Board order, and the top waiting Card gets the next free Engineer ([Card Lifecycle](card-lifecycle.md), "Which Card gets an Engineer"). While it waits, its Stop is `engineer-waiting`, which is no Delay ([conductor#359](http://127.0.0.1:3000/dendral/conductor/issues/359)) (kept by `test/features/conductor_359_test.exs`).
- **The TokenCounter tracks daily usage.** The TokenCounter Sensor reads model usage logs and sums **Token use** (fresh input tokens, cache-read tokens, and output tokens) for each **Eastern day**.
- **Conductor marks incomplete history days.** At first startup, Conductor seeds past days from cached reports as **Filled days**. If log history is missing or incomplete for a date, Conductor marks that date as a **Partly counted day**.
- **The TokenCounter reads Engineer usage.** The TokenCounter Sensor reads the usage of each active Engineer and sends it to the StateKeeper as a Fact. Conductor deduplicates each record with a unique **Use ID**.

---

## 4. Blue and Green Deploys and RollBack

Conductor runs two copies on the host: **Blue** (port 4011) and **Green** (port 4012). One copy holds the lock and does the work ([Security and Policy](security-and-policy.md#4-the-lock)). The other copy stays idle until a **Deploy**.

**The front door** is the one fixed address of Conductor: port 4010. The Owner, the hook of each session and every other caller ask one port, whichever copy works.

- Only the copy that holds the lock answers on port 4010. The work of the copy holds the front door, so the front door moves with the lock in the hand-over and in RollBack. (kept by `test/features/conductor_132_test.exs`)
- `make status` names the working copy, its port and its commit. (kept by `test/features/conductor_132_test.exs`)
- The status command is a Mix task, not a shell script, so it needs no line in `config/shell-scripts.allowed`. (kept by review: the status command is a mix task, not a script)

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

1. **Conductor starts the new version on the standby copy.** Every minute, the working copy reads the newest master commit. It builds the commit in the free copy as a release of `MIX_ENV=prod`, the way Phoenix deploys an app. Then it runs the migrations of the release on the one database, and starts the release as the standby. So no dev-only code runs in a copy. Each copy is built and run from its own folder: the build steps and the server of the new copy get no `RELEASE_` variable of the old copy, so the new release boots with its own settings, and a change to `config/` reaches the very next Deploy ([conductor#374](http://127.0.0.1:3000/dendral/conductor/issues/374)) (kept by `test/conductor/runtime/deploy/standby_env_test.exs` and `test/features/conductor_374_test.exs`).
2. **The standby runs a smoke test.** The standby checks its web page and reads the Board, on the new schema. It does no work until it holds the lock.
3. **Conductor transfers the single-writer lock.** When the smoke test passes, the working copy stops its work and lets go of the lock. The standby takes the lock and starts the work.
4. **Conductor recovers from failed self-updates.** If the build, the migration or the smoke test fails, Conductor stops the standby and keeps the working copy. The working copy keeps working on the migrated database, because each migration only adds ([Changing Code](changing-code.md#when-conductor-needs-two-cards)). Conductor writes the commit and the error to `~/conductor/deploy-failed`, and does not try that commit again.
5. **The old copy rolls back a new copy that crashes (RollBack).** After the hand-over, the old copy does no work and watches the new copy for the watch time (`watch_secs`, 5 minutes). When the lock frees in that time, the new copy crashed: the old copy stops what is left of it, writes its commit to `~/conductor/deploy-failed`, takes the lock back and works again on its last good commit. No person runs `make start`. When the watch time passes, the old copy exits, and a later exit of the new copy starts no RollBack. The new copy deploys nothing in the watch time, so no Deploy changes the folder of the old copy.
6. **The start command starts no second copy.** When a copy holds the lock, `make start` names it and starts nothing. Otherwise it builds the release of Blue, migrates, and starts it, with the same steps as a Deploy. The new copy gets each setting of its shell that `.env.example` names and that has a value, and no other name of that shell (kept by `test/features/conductor_328_test.exs`). `.env.example` is the one list of the setting names: `make start` reads its names when Conductor compiles, and holds no list of its own (kept by review: no test reads whether a second list exists).
7. **Conductor starts at boot.** Each `make start` installs a systemd user unit that runs `make start` at each boot of the workstation. So a restart of the machine stops no Card for long, and step 6 keeps a second start from starting a second copy. The unit starts at boot only when lingering is on for Conductor's user: when it is off, `make start` prints the one step that needs root, `sudo loginctl enable-linger <user>`. On WSL, Windows must also start WSL at boot: a Task Scheduler task "At startup" runs `wsl.exe -d <distro> --exec /bin/true`, and `/etc/wsl.conf` holds `[boot] systemd=true`. A developer who does not want the boot start runs `make boot-off`: `make start` then installs no unit until `make boot-on`.

---

## 5. CI Checks and Code Boundaries

Before GitHost allows a merge, CI runs automated checks to protect code structure and rule parity:

- **Module boundaries (the `boundary` compiler):** The build fails on each crossing that [Boundary](boundary.md#how-conductor-keeps-the-rules) lists.
- **Style and safety rules (Credo):** Custom Credo checks block unsafe patterns, such as a permission defined outside the policy, an API action with no permission, or a GitHost call inside the loop.
- **Event publisher test:** A test fails the build when a module other than the StateKeeper publishes a Card Event ([Signal Loop and State](loop-and-state.md#5-events-checks-and-commands)).
- **Shortcut tag validation:** CI checks every shortcut tag on every commit ([Validation and Review](validation-and-review.md#6-shortcut-tags)).
- **Rule and term parity:** Tests verify that each Check and Command is a bold term of `guides/ubiquitous-language.md` (`test/architecture/term_parity_test.exs`), and that every Transition module names only Check modules that exist (`test/architecture/transition_parity_test.exs`).
- **Marker posts:** A test fails the build when a module other than a Command posts a comment on a Card, so each marker comment comes from a Command (`test/architecture/marker_posts_test.exs`).
- **Retired words:** The word check fails the build on each word of `priv/retired_words.txt`, such as the old name of a Check, and names the file, the line and the new word (`Conductor.RetiredWords`). CI runs it on every pull request, also one that changes only text. It skips the decision log and the recorded Gitea answers, which keep the words as they were.
- **GitHub shows only master:** After each merge, the job `publish-github` of the workflow Publish to GitHub pushes master to the public GitHub repo, and deletes each other branch there ([conductor#398](http://127.0.0.1:3000/dendral/conductor/issues/398)) (kept by `test/features/conductor_398_test.exs`). The job needs the job `history-scan`, so CI publishes no commit before the scan of every commit passes (kept by `test/architecture/publish_github_needs_history_scan_test.exs`). Each commit is scanned before it goes public (kept by `test/features/conductor_402_test.exs`). The workflow runs on no pull request, so no pull request waits on the publish ([conductor#402](http://127.0.0.1:3000/dendral/conductor/issues/402)). The job reads the GitHub key only from an Actions secret, and no log shows it (kept by `test/architecture/publish_github_key_never_logged_test.exs`). The push is never a force push: when GitHub refuses it, the job fails and names the refused push. The Owner adds the key once, in the repo's Settings > Actions > Secrets, and deletes the old Gitea push mirror, which copied every branch.
- **Changed-line coverage:** CI fails a pull request when a line that it changes has no test cover (diff-cover). "CI compares each pull request with the master commit that the run read at its start." Each job reads master once, in its step "Code changed?", and the diff-cover step compares with that commit, so a merge on master during a run never turns it red. The `lint-workflows` job and `mix test` fail a job that reads master twice ([conductor#368](http://127.0.0.1:3000/dendral/conductor/issues/368)) (kept by `test/features/conductor_368_test.exs`, `test/architecture/one_master_read_test.exs`). A tool that a step starts counts as a read too: on CI, Playwright reads its git info with a shallow fetch of master, which cuts the history, so each Playwright config turns that info off. Then a pull request whose branch is behind master gets a real coverage result ([conductor#385](http://127.0.0.1:3000/dendral/conductor/issues/385)) (kept by `test/features/conductor_385_test.exs`, `test/architecture/one_master_read_test.exs`).
- **Tests leave the workspace repo as it was:** A test writes only inside its own tmp folder, never into the git repo of the workspace. Each `mix test` fails when its tests changed the HEAD, the refs or the shallow file of that repo, and names each change ([conductor#385](http://127.0.0.1:3000/dendral/conductor/issues/385)) (kept by `test/support/workspace_git.ex`).
