# The screen designs

The four screens of the open-source release share one design ([card 248](https://git.dendral.net/dendral/conductor/issues/248)).
Each design is a whole page in fake data, at desktop and phone width, in each of its data states. The Owner approves
each screen in the side doc; the parts that repeat across the approved screens then become Phoenix function components,
each with its story page of states. Each screen Card builds its page and tests it against its design.

Side doc: https://claude.ai/artifact/ABfVFkt5BCQY2VSc5pwmzJ

## Screens

| Screen | Design | States | Card | Approved |
|---|---|---|---|---|
| Landing page | `landing.html` | page | conductor#46, changed by conductor#656 and conductor#716 | Approved 2026-12-22: "Okay, this looks terrific. Let's ship and deploy it. Just make sure that you don't get rid of the existing functionality of the themes and everything." |
| Progress page | `progress.html` | empty, one, short, long, error | conductor#182 | Approved 2026-12-05: "Okay, this looks great. It really looks fantastic. It's small, so I'm sure there's some details that I would notice if it was bigger, but I approve all these. Like I can always, make changes later. But this stuff looks great. And the whole idea of using components sounds great. So and I'm fine with read-only for this release." |
| Public board | `board.html` | empty, one, short, long, error | a Card after the release | Approved 2026-12-05: "Okay, this looks great. It really looks fantastic. It's small, so I'm sure there's some details that I would notice if it was bigger, but I approve all these. Like I can always, make changes later. But this stuff looks great. And the whole idea of using components sounds great. So and I'm fine with read-only for this release." |
| Controls page | `controls.html` | empty, saved, invalid, error | conductor#203 | Approved 2026-12-05: "Okay, this looks great. It really looks fantastic. It's small, so I'm sure there's some details that I would notice if it was bigger, but I approve all these. Like I can always, make changes later. But this stuff looks great. And the whole idea of using components sounds great. So and I'm fine with read-only for this release." |

The data states ([dendral/guides `testing.md`, "The Data States"](https://git.dendral.net/dendral/guides/src/branch/master/testing.md#the-data-states-zombies)):
`empty` is no data, `one` one item, `short` a few, `long` more than a screen holds, with long titles, and `error` a
source that does not answer. The landing page has no data. The Controls page is a form: `empty` is the start values
before the first save, `saved`, `invalid` a value out of range, and `error` a save that failed. The built Controls
page is read only (the Owner, 2026-12-07), so it shows the panels without the form, in its own states: `start` (next
to `empty`), `saved` and `moved` (next to `saved`: a saved limit, and a limit that the change failure rate moved), and
`error` (the StateKeeper does not answer). `../controls.spec.mjs` compares each one with
`../baselines/controls-<state>-<width>.png`, as `../stories.spec.mjs` does for the story pages. The Owner approved
these eight pictures of the built page, which CI run 19121 printed, on 2026-12-07 in a comment on conductor#203: "yes".

The Owner approved the four screens in chat with the TechLead on 2026-12-05 (the words in each row); the side doc
holds the same approval. The public board stays read only. On 2026-12-07 the Owner moved the public board out of
conductor#182 into a Card after the release, as it needs a public host; conductor#182 builds the Progress page. On
2026-12-07 the Owner approved the pictures of the built Progress page, `../baselines/progress-*` in each data state at
both widths, and the changed pictures of the lane story, `../baselines/story-lane-1440.png` and
`../baselines/story-lane-390.png`, all from the CI run of conductor#182's commit 7ea66bd: "Pictures look good". The landing page takes the Owner's changes of the Card's
Design: "the only thing I want to do is I want to make sure that the 3JS animation is still in this design", the still
picture that fades into the motion, and no flash of unstyled content (below).

## The landing page's motion and first paint

- The hero runs the live site's canvas motion: `hero-motion.js` (the sculpture) and `anamorphic-lens.js` (the lens
  pass), from dendral/conductor-landing-site `public/`. The page fades in on the motion's first frame, or on
  `hero-first-frame.webp`, a still picture of that frame, when the motion cannot run; `hero-choice.js` picks one before
  the fade, and the browser fetches the picture only then (conductor#387). The adapters of the block "Make it yours" show no icon (conductor#364).
  These scripts are ES modules in `assets/js/landing/`: the real page bundles them through `app.js`, and
  `landing.html` loads the same files from `/js/landing/` (`../serve.mjs`), so the two never differ (conductor#46).
- Under reduced motion all of it stops and the still picture shows; the pictures of `../shoot.mjs` use reduced motion.
- No flash of unstyled content: the theme is set before the first paint, the critical rules sit in the head, Inter is
  preloaded and never swaps from a fallback face (`font-display: block` in the theme file), and the hero picture has
  its size. `ready.js` shows only the centered wing mark until Inter and the hero (the first frame or the still picture) are ready, then
  fades the page in; while Inter is late, or if it never loads, only the wing mark shows. The rules are in `assets/css/landing.css` and the script is
  `assets/js/landing/ready.js`; the real page and the design share both (conductor#46).

The pictures of the landing page move too ([conductor#656](https://git.dendral.net/dendral/conductor/issues/656)): the
front Lane card walks to Merged and the next one takes its place, and a line crosses out each old step. The Owner
approved this look on 2026-12-22 in the mockup `landing-0.2.1-mockup.html` of the branch `design/656-landing`, which
is one dark file. `landing.html` holds it on the theme, in light and in dark. Its script is
`assets/js/landing/pictures.js`, and under reduced motion the pictures stand still (kept by `../landing.spec.mjs`).

On a desktop the title of the intro spans both columns, and the promises and the Lane cards below it have the same
height ([conductor#716](https://git.dendral.net/dendral/conductor/issues/716)) (kept by `../landing.spec.mjs`). The
Owner approved this layout on 2026-12-23, as mockup A of that Card.

## Components

The parts that repeat across the approved screens are the function components of `ConductorWeb.ScreenComponents`
(`lib/conductor_web/components/screen_components.ex`), and those of the landing page alone of
`ConductorWeb.LandingComponents` and, for its pictures, `ConductorWeb.LandingPictures` (conductor#656). Each has one story page in the Phoenix Storybook, at
`/storybook/screen/<story>` in dev, that holds all its states; the states are the variations of its story.

| Part | Module | Story | States |
|---|---|---|---|
| Wing mark (`wing_mark/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/wing_mark.story.exs` | bar, header, splash |
| Top bar (`top_bar/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/top_bar.story.exs` | app, menu_open, public |
| Side menu (`side_menu/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/side_menu.story.exs` | progress, controls |
| Hero scene (`hero_scene/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/hero_scene.story.exs` | still |
| Page title (`page_title/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/page_title.story.exs` | title, with_line, long |
| Panel (`panel/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/panel.story.exs` | loading, empty, one, short, long |
| To-do row (`to_do_row/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/to_do_row.story.exs` | delay, wait, long |
| Alert (`notice/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/notice.story.exs` | error, saved, long |
| Number field (`number_field/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/number_field.story.exs` | start, with_unit, invalid |
| Theme switch (`theme_switch/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/theme_switch.story.exs` | switch |
| Section (`section/1`) | `ConductorWeb.LandingComponents` | `storybook/screen/section.story.exs` | with_picture, one_column |
| Paragraph under a heading (`lead/1`) | `ConductorWeb.LandingComponents` | `storybook/screen/lead.story.exs` | short, long |
| Link of the promise (`promise/1`) | `ConductorWeb.LandingComponents` | `storybook/screen/promise.story.exs` | short, long |
| Block of "It's easy to use" (`block/1`) | `ConductorWeb.LandingComponents` | `storybook/screen/block.story.exs` | with_text |
| Step (`step/1`) | `ConductorWeb.LandingComponents` | `storybook/screen/step.story.exs` | step, with_text, last |
| Adapter (`adapter/1`) | `ConductorWeb.LandingComponents` | `storybook/screen/adapter.story.exs` | short, long |
| Deck of Lane cards (`lane_deck/1`) | `ConductorWeb.LandingPictures` | `storybook/screen/lane_deck.story.exs` | still |
| Panel of a picture (`picture/1`) | `ConductorWeb.LandingPictures` | `storybook/screen/picture.story.exs` | panel |
| Moment of the night (`moment/1`) | `ConductorWeb.LandingPictures` | `storybook/screen/moment.story.exs` | broke, conductor, done, idle |
| Act of an agent (`attempt/1`) | `ConductorWeb.LandingPictures` | `storybook/screen/attempt.story.exs` | passed, broke_a_rule |
| Home of a user (`user_home/1`) | `ConductorWeb.LandingPictures` | `storybook/screen/user_home.story.exs` | you, agent |
| Graph of sample Cards (`sample_graph/1`) | `ConductorWeb.LandingPictures` | `storybook/screen/sample_graph.story.exs` | graph |

`Conductor.StoryPages` (`test/support/story_pages.ex`) saves each story page and each story state as the Storybook
draws it: `MIX_ENV=test mix run test/visual/stories.exs`. `../shoot.mjs` takes the pictures of the states at 1440 px and
390 px, next to the pictures of the screens, so a story state can be compared with the part on its screen. The landing
page's buttons are daisyUI classes. `../landing.spec.mjs` compares the real page
with `landing.html` at 1440 px and 390 px, pixel for pixel, in the same run (conductor#46).

## Other components of the pages

Each function component that a page uses has its story page (conductor#396). The story check,
`test/support/story_check.ex`, fails on one with none and names it (kept by
`test/architecture/each_used_component_has_a_story_test.exs`). The parts of the table above are on the approved screens. The parts below are not, so they have
no design to look like: the big cards of the start page, the new-tab buttons of the landing page (the design has no
span around its buttons), and the notices, icons and layout of the app pages. The visual test compares their story
pages with their baselines, as for the parts above.

On 2026-12-09 the Owner approved the 24 baselines of conductor#396 in a comment on that Card: the 12 new story pages
(the six parts of this table, and the theme switch and the five landing parts of the table above), at 1440 px and 390
px, from CI run 19827: "Images approved". The approval holds the state `both` of the flash group as the page draws it
today: the error notice covers the info notice.

| Part | Module | Story | States |
|---|---|---|---|
| Big card (`big_card/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/big_card.story.exs` | progress, controls, docs |
| New-tab button (`new_tab/1`) | `ConductorWeb.LandingComponents` | `storybook/screen/new_tab.story.exs` | accent, outline, small |
| Flash notice (`flash/1`) | `ConductorWeb.CoreComponents` | `storybook/screen/flash.story.exs` | info, error, with_title |
| Flash group (`flash_group/1`) | `ConductorWeb.Layouts` | `storybook/screen/flash_group.story.exs` | empty, both |
| Icon (`icon/1`) | `ConductorWeb.CoreComponents` | `storybook/screen/icon.story.exs` | default, accent, muted, spinning |
| App layout (`app/1`) | `ConductorWeb.Layouts` | `storybook/screen/app.story.exs` | progress, controls, menu_open |
| Loading mark (`loading_mark/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/loading_mark.story.exs` | default |
| Skeleton bars (`skeleton_bars/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/skeleton_bars.story.exs` | default |

## Components of the Engineers panel

The Owner approved the mockup of the Engineers panel of the Progress page, `progress-lanes.html`, on 2026-12-12 in chat
with the TechLead: "This looks really good", "Ok this works" (also the side doc
https://claude.ai/artifact/CNWCWtckmbUBg1QeH8y5rZ, version 39). Its rules are in `progress-lanes.css`, on the one theme,
with the look of the approved page; `designs.css` imports them. The parts of the panel are the function components of
`ConductorWeb.LaneComponents` (conductor#453), each with its story page in the states below, drawn with the mockup's two
data sets (`ConductorWeb.Storybook.LaneSamples`). The Owner compares each story page with the mockup. Card 427 builds the
Progress page from these parts.

On 2026-12-12 the Owner compared the story pages of conductor#453 (pull request 458) with the mockup and approved them
in chat with the TechLead: "The PR looks good. You can merge it." The approval holds the 28 pictures
`../baselines/story-<part>[-light]-<width>.png` of the seven parts of the table below.

| Part | Module | Story | States |
|---|---|---|---|
| Status pill (`status_pill/1`) | `ConductorWeb.LaneComponents` | `storybook/screen/status_pill.story.exs` | each_state, in_transition, arriving, broke_after_transition |
| Lane strip (`lane_strip/1`) | `ConductorWeb.LaneComponents` | `storybook/screen/lane_strip.story.exs` | on_time, late, delayed |
| Lane stack (`lane_stack/1`) | `ConductorWeb.LaneComponents` | `storybook/screen/lane_stack.story.exs` | trimmed, long_title, other_repo |
| Graph card (`graph_card/1`) | `ConductorWeb.LaneComponents` | `storybook/screen/graph_card.story.exs` | working, ci, draft, pending, done, picked, hotspot, other_milestone, no_milestone |
| Dependency tray (`dependency_tray/1`) | `ConductorWeb.LaneComponents` | `storybook/screen/dependency_tray.story.exs` | milestone_link, no_milestone |
| Engineers panel (`engineers_panel/1`) | `ConductorWeb.LaneComponents` | `storybook/screen/engineers_panel.story.exs` | empty, usability, parity, loading |
| Milestones panel (`milestones_panel/1`) | `ConductorWeb.LaneComponents` | `storybook/screen/milestones_panel.story.exs` | empty, few, picked, shipped_empty, shipped |
| Milestone drawer (`milestone_drawer/1`) | `ConductorWeb.LaneComponents` | `storybook/screen/milestone_drawer.story.exs` | closed, open, no_cards, one_card, all_done, none_done, long_name, shipped, loading, still_open, still_open_in_repos |
| Milestone graph (`milestone_graph/1`) | `ConductorWeb.LaneComponents` | `storybook/screen/milestone_graph.story.exs` | hotspot, other_milestone, no_milestone, two_repos, wide, picked |
| Milestone bar (`milestone_bar/1`) | `ConductorWeb.LaneComponents` | `storybook/screen/milestone_bar.story.exs` | empty, part, all_done, shipped |

The approval of 2026-12-12 holds the seven other parts. Card 476 added the milestone graph under the tray.

### The Milestones panel

Card 485 builds the Milestones panel under the Engineers panel, as the Owner approved it on 2026-12-16 in mockup
version 19 (https://claude.ai/artifact/46nGVVJX8c8vFrouPcfP4x): "Ok this looks good enough. Let's go with this. make
sure it has a storybook for new components with the different data cases and states". One closed drawer for each open
milestone, in priority order, holds the squared graph of all its Cards (`ConductorWeb.MilestoneLayout`); the tray under
the Engineer Card on top holds one link to the drawer of its milestone. The draft chips and the neighbours of the tray
are gone. The samples of the stories are the open milestones of 2026-12-16 (`lib/conductor_web/storybook/milestones.json`)
and a few milestones made for the states that they lack. Each story page of a part of the two panels draws with no
two texts on top of each other and no sideways scroll, at 1440 px and 390 px (kept by `test/visual/stories.spec.mjs`).
The Owner approves the new pictures on the pull request of conductor#485.

### The built Progress page with the Engineers panel

Card 427 builds the Progress page from these parts: the Engineers panel replaces the lanes of `progress.html`, and its
tray is the page's only graph of the milestone, so the page has no Roadmap panel (the TechLead, 2026-12-13, answering
the Engineer's question on conductor#427). The old `status_badge/1` and `lane/1` and their stories are gone, so one idea
has one component. `../progress.spec.mjs` compares the built page with `../baselines/progress-<state>-<width>.png`, and
fails when the page scrolls sideways. The Owner approves the ten new pictures on the pull request of conductor#427.

## The motion of the Progress page

The mockup `progress-motion.html` shows each motion of the Progress page. Each numbered button replays one motion.
The Owner approved the mockup on the branch `design/progress-motion`. The approval holds items 1 and 3 to 7, and reduced
motion. The Owner also approved items 2 (the merged-today count) and 8 (the Performance charts) on 2026-12-18. Its rules are in `progress-motion.css`, on the one theme; `designs.css` imports them.

| Design | Card | Approved |
|---|---|---|
| `progress-motion.html` | conductor#569 | Approved 2026-12-18: items 1 and 3 to 7, and reduced motion |
| `progress-motion.html` | [conductor#582](https://git.dendral.net/dendral/conductor/issues/582) | Approved 2026-12-18: items 2 and 8 |
| `progress-motion.html` | [conductor#662](https://git.dendral.net/dendral/conductor/issues/662) | Approved 2026-12-21: the milestone row of two lines, "Beautiful. Approved" |
| `progress-motion.html` | [conductor#667](https://git.dendral.net/dendral/conductor/issues/667) | Approved 2026-12-21: the calm bar, mockup version 6 (https://claude.ai/artifact/3dXJyvXJt6mB8mpZnojy4f), "that's approved. Bring that over to build. It looks great." |

The milestone row of two lines (conductor#662): line 1 holds the name on the left and the count on the right, with
the close date beside the count on a Shipped row; line 2 holds the bar, 4 px thick, from the start of the name to the
right edge. Every bar of a panel starts and ends at the same x (kept by `test/visual/milestone_bars.spec.mjs`). The
Owner approved the row on 2026-12-21: "Beautiful. Approved". `progress-motion.html` holds the approved row, and is
the evidence of the approval. `progress.html` and `progress-lanes.html` hold no milestone row. The new pictures of the
row's story pages match it (kept by `test/visual/stories.spec.mjs`).

The calm bar (conductor#667): an open milestone's bar shows its done and running parts at 80 % of their colors; a
shipped milestone's bar shows its done part in a dark muted green at full color, and its name is dimmed. The light
theme draws the open done part in a darker green than its accent. The Owner approved the bar on 2026-12-21, in
version 6 of the mockup, after version 5 made the open milestones "look like they're disabled". The
[decision](../../../docs/decisions/20261221192047-a-milestone-bar-is-calm-and-a-shipped-bar-is-muted.md) records the
choice. Each bar color passes 3:1 against the track and the panel (kept by `test/conductor_web/components/milestone_bar_contrast_test.exs`). The
"Merged today" pill centers its dot, label and count on one line, on the Owner's word of the same day (kept by
`test/conductor_web/live/progress_live_test.exs`). The page and the story pages match the approved design (kept by
`test/visual/progress.spec.mjs` and `test/visual/stories.spec.mjs`).

## Components of the Performance tray

The Performance tray of the Progress page draws each of today's measures as a dashboard sparkline
([conductor#582](https://git.dendral.net/dendral/conductor/issues/582)). Its design is item 8 of the approved mockup `progress-motion.html`, not the screen `progress.html`, so
these parts have no screen to look like. The Owner compares each story page with the mockup. The info pop-up of a measure
([conductor#645](https://git.dendral.net/dendral/conductor/issues/645)) follows the approved design "Progress chart info pop-up".
The tile "Cards done per day" ([conductor#733](https://git.dendral.net/dendral/conductor/issues/733)) is the same parts over the full width. [The decision record](../../../docs/decisions/20261224040245-the-cards-of-each-day-come-from-the-saved-measures.md) says why.
The section Capacity ([conductor#732](https://git.dendral.net/dendral/conductor/issues/732)) is the same tile six times, in two rows. The Owner
approved its mockup on 2026-12-23: "Looks good to me." `../progress.spec.mjs` keeps its pictures in dark and in light.

| Part | Module | Story | States |
|---|---|---|---|
| Measure (`measure/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/measure.story.exs` | loading, on_goal, off_goal, far_off_goal, not_measured |
| Info icon and pop-up of a measure (`measure_info/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/measure_info.story.exs` | off_scale, caveat, rising |
| Chart of the hours, or of days (`trend_line/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/trend_line.story.exs` | empty, one, on_goal, off_goal, far_off_goal, no_value_first, no_band, days |

## The visual test

A story page holds all the states of its part, so one picture of the page at a width covers the part (the Owner: "The
good news is storybook means one image per page."). `../stories.spec.mjs` (Playwright, as `dendral-dashboard/e2e`)
opens each story page at 1440 px and 390 px in a real browser and compares the picture of its states with
`../baselines/story-<part>-<width>.png`. No pixel may change (`maxDiffPixels: 0`; kept by
`test/visual/stories.spec.mjs`). `test/conductor_web/storybook_visual_test.exs` saves the pages and runs it: `mix test
--only e2e`, which the job e2e of CI runs.

Each run draws with the Chromium and the fonts that `flake.nix` pins, on the workstation and in CI, so a baseline made
on the workstation matches CI pixel for pixel ([the decision](../../../docs/decisions/20261210000937-visual-baselines-from-the-nix-pinned-browser.md)).
A spec that takes pictures fails outside `nix develop`. The pages load no font from outside the app, and draw their
text in the Inter that the app bundles (`assets/css/app.css`; kept by `test/visual/landing.spec.mjs` and
`test/visual/favicon.spec.mjs`).

To add or change a baseline, run `make baselines`. It writes each missing or changed picture into `../baselines/`.
Look at each changed picture, and commit it. CI only compares. A picture that differs from its baseline, or has no
baseline, fails the run with one log line that names the baseline file and the count of pixels that differ
(`../reporter.mjs`). CI keeps the pictures of the failed run (the new picture, its baseline and their diff) as the
artifact `visual-pictures`; no picture goes into the log. `BASELINES=<folder>` compares with the pictures of another
folder.

The start page (conductor#363) has no design file: its plan was a plain page from the parts above, and the Owner's
design changes of 2026-12-08 on the Card added the landing hero's motion as its background (`hero_scene/1`). The
pictures show the still hero picture, as the saved page runs no script. `../start.spec.mjs` compares the page in each
theme with `../baselines/start-<theme>-<width>.png`, as `../controls.spec.mjs` does. The Owner approves the pictures
on the Card, before the merge. `../start_menu.spec.mjs` takes no picture: it opens the page that
Conductor serves and checks that the side menu loads closed and slides in on the icon.

## Where the design comes from

- The landing page: the approved design of Dendral-Platform PR 725 (`dendral-platform/test/visual/designs/`), moved from
  plain CSS onto the theme; its look stays.
- The app pages: the Dendral Dashboard's design language (`dendral-dashboard/docs/DESIGN.md`): the color rule, the
  header with the page title and the side-panel icon, short tiles, a line on a grey normal band, 44 px touch targets,
  motion that stops under reduced motion.
- daisyUI's components where they fit: `btn`, `badge`, `card`, `alert`, `input`, `fieldset`, `tooltip`.
- The one theme: the daisyUI theme pair `dark` and `light` of `assets/css/app.css`. The color rule is written there.

## Files

- `<screen>.html`: the design. `?state=<state>` shows one state, `?theme=light` the light theme; a bar at the foot
  switches the states. `mockup.js` holds the switches. The landing page's first paint and motion are the modules of
  `assets/js/landing/`, which the real page shares.
- `designs.css`: the theme of `assets/css/app.css`, with the rules of the landing page that classes cannot hold
  (`assets/css/landing.css`, which `app.css` imports).
  `mix tailwind designs` builds it into `out/designs.css` (not in git).
- `../shoot.mjs`: the pictures of each screen, state and width, into `test/visual/out/` (not in git):
  `mix tailwind designs && (cd test/visual && npm ci && node shoot.mjs)`, in `nix develop`.

- `../open_designs.mjs`: the end-to-end check. A real browser opens each screen of the table in each state at 1440 px
  and 390 px, and reports the state it shows, its width and its errors. The first scenario of
  `test/features/conductor_248_test.exs` runs it: `mix test --only e2e` (CI runs it).
  `../serve.mjs` holds what it shares with `../shoot.mjs` and `../stories.spec.mjs`: the table, the small server and
  the browser page.

`test/features/conductor_248_test.exs` checks this table, the states of each design and the theme;
`Conductor.DesignValues` finds a literal color or length outside the theme file, and
`test/architecture/theme_values_test.exs` proves that it finds each kind of literal.
