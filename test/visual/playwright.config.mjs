// The browser tests of test/visual/, as dendral-dashboard/e2e:
// - stories.spec.mjs, the visual test of the Storybook (conductor#248, Step 5): it opens each story page at 1440 px and
//   390 px and compares one picture of it with its baseline in baselines/. Each run, on the workstation and in CI, uses
//   the Chromium and the fonts that flake.nix pins, so a baseline made in `nix develop` matches CI pixel for pixel
//   (README.md of designs/, "The visual test").
// - progress.spec.mjs, the visual test of the Progress page (conductor#182): the same, for the page in each data state.
//   Its own projects, so a run of the Storybook's projects never needs the saved Progress pages.
// - controls.spec.mjs, the visual test of the Controls page (conductor#203): the same, for the read-only page in each of
//   its states. Its own projects, so a run of the Storybook's projects never needs the saved Controls pages.
// - start.spec.mjs, the visual test of the start page (conductor#363): the same, for the page in each theme. Its own
//   projects, so a run of the Storybook's projects never needs the saved start pages.
// - start_menu.spec.mjs, the side menu of the start page (conductor#363, scenario 5): it opens the page that Conductor
//   serves at 1440 px and 390 px, with motion allowed, and presses the side-panel icon. It takes no picture.
// - side_menu.spec.mjs, the side menu of the app pages (conductor#383): it opens the pages that Conductor serves at
//   1440 px and 390 px, with motion allowed, and watches the menu slide in and out. It takes no picture.
// - status_pill.spec.mjs, the transition of the status pill (conductor#492): it opens the story page of the pill at
//   1440 px and 390 px, with motion allowed, and watches it fold and extend. It takes no picture.
// - progress_top.spec.mjs, the card on top of the Engineers panel and its tray (conductor#497): it opens the Progress
//   page that Conductor serves at 1440 px and 390 px, presses a Lane card and reconnects the page. It takes no picture.
// - progress_motion.spec.mjs, the motion of the Progress page (conductor#569): it opens the Progress page that Conductor
//   serves at 1440 px, changes the world of its feature test through STEP_URL, and records each animation. It runs once
//   with motion allowed and once with reduced motion, where nothing may move. It takes no picture. Its test of a drawer
//   that opens with its graph runs at 390 px too (conductor#697).
// - lane_slide.spec.mjs, the slide of the Lane cards at a new or a merged card (conductor#661): it opens the Progress page
//   that Conductor serves at 1440 px and 390 px, changes the world through STEP_URL while the page is connected or
//   while its socket is down, and records each animation. It runs once more with reduced motion. It takes no picture.
// - measure_info.spec.mjs, the info pop-up of each Performance chart (conductor#645): it opens a saved Progress page at
//   1440 px and 390 px, opens pop-ups and compares one picture of each with its baseline.
// - milestone_bars.spec.mjs, the milestone row of two lines (conductor#662): it opens the story page of the Milestones
//   panel at 1440 px and 390 px and checks that every bar of a panel starts and ends at the same x. It takes no picture.
// - still_open.spec.mjs, the line of a finished milestone that a repo still holds open (conductor#715): it opens the
//   Progress page that Conductor serves at 1440 px and 390 px, and presses the link of a repo. It takes no picture.
// - favicon.spec.mjs, the favicon of each page in light mode (conductor#370, scenario 2). It takes no picture.
// - landing.spec.mjs, the end-to-end checks of the landing page (conductor#46): it opens the page that Conductor serves
//   at 1440 px and 390 px with motion stopped, and the tests tagged @motion with motion allowed too (conductor#774). Its
//   reference picture is the approved design, taken in the same run; its only baselines are the pictures of the page in
//   light and dark (conductor#364).
import { defineConfig } from "@playwright/test"

// One way to draw a page: no GPU, no font hinting, one device pixel for each CSS pixel. With the Chromium and the fonts
// of flake.nix, these make the same pixels on each host (conductor#406). serve.mjs launches its browser with them too.
export const launchOptions = { args: ["--font-render-hinting=none", "--disable-gpu"] }

const stories = { testMatch: ["stories.spec.mjs"] }
const base = process.env.BASELINES ?? "{testDir}/baselines"
// progress-<state>-<width>.png, controls-<state>-<width>.png and start-<theme>-<width>.png: the test names the width, as the Storybook's project
// names do.
const progress = { testMatch: ["progress.spec.mjs"], snapshotPathTemplate: `${base}/{arg}{ext}` }
const controls = { testMatch: ["controls.spec.mjs"], snapshotPathTemplate: `${base}/{arg}{ext}` }
const start = { testMatch: ["start.spec.mjs"], snapshotPathTemplate: `${base}/{arg}{ext}` }
const startMenu = { testMatch: ["start_menu.spec.mjs"] }
const sideMenu = { testMatch: ["side_menu.spec.mjs"] }
// status_pill.spec.mjs (conductor#492) takes no picture: it watches the pill fold and extend, with motion allowed.
const statusPill = { testMatch: ["status_pill.spec.mjs"] }
// progress_top.spec.mjs (conductor#497) takes no picture: it reads the card on top and its tray after a reconnect.
const progressTop = { testMatch: ["progress_top.spec.mjs"] }
// progress_motion.spec.mjs (conductor#569) takes no picture: it records the motion of the page, with motion allowed
// and with reduced motion.
const progressMotion = { testMatch: ["progress_motion.spec.mjs"] }
// lane_slide.spec.mjs (conductor#661) takes no picture: it records the slide of the Lane cards, also after a reconnect.
const laneSlide = { testMatch: ["lane_slide.spec.mjs"] }
// measure_info.spec.mjs (conductor#645): the info pop-up of each Performance chart on a saved Progress page, at 1440
// px and as the phone drawer at 390 px. measure-info-<side>-<width>.png: the test names the width.
const measureInfo = { testMatch: ["measure_info.spec.mjs"], snapshotPathTemplate: `${base}/{arg}{ext}` }
// milestone_bars.spec.mjs (conductor#662) takes no picture: it measures the bar of each milestone row.
const milestoneBars = { testMatch: ["milestone_bars.spec.mjs"] }
// still_open.spec.mjs (conductor#715) takes no picture: it presses the link of a repo in a milestone row.
const stillOpen = { testMatch: ["still_open.spec.mjs"] }
// favicon.spec.mjs (conductor#370) takes no picture: it reads the colors of the icon in light mode.
const favicon = { testMatch: ["favicon.spec.mjs"] }
// The design's picture, the reference of "the page matches its design", is taken in each run and never committed. The
// pictures of the page in light and dark (conductor#364) are baselines: baselines/landing-<theme>-<width>.png.
const landing = {
  testMatch: ["landing.spec.mjs"],
  snapshotPathTemplate: "{testDir}/out/landing/{arg}-{projectName}{ext}",
  expect: {
    toHaveScreenshot: { animations: "disabled", caret: "hide", maxDiffPixels: 0, pathTemplate: `${base}/{arg}{ext}` },
    toMatchSnapshot: { maxDiffPixels: 0 },
  },
}

export default defineConfig({
  testDir: ".",
  // One test at a time on the workstation. The jobs e2e-1 and e2e-2 of CI set PLAYWRIGHT_WORKERS=2 (conductor#613).
  // So each part runs 2 tests at once. Not more: a test that waits a fixed short time fails on a full machine
  // (docs/decisions/20261209225301-tests-run-in-partitions.md, item 4). The tests of one file run in
  // order, unless a run asks for --fully-parallel (Conductor.MenuBrowser.run_once/3, conductor#771).
  workers: Number(process.env.PLAYWRIGHT_WORKERS ?? 1),
  // No git info in the report: on CI, Playwright reads it with a shallow fetch of master into the repo of CI, and that
  // cut the history that the coverage step compares with (conductor#385).
  captureGitInfo: { commit: false, diff: false },
  fullyParallel: false,
  retries: 0,
  // One line for each test, and no picture in the log; the pictures of a failed test go to out/pictures/ (reporter.mjs).
  reporter: [["./reporter.mjs"]],
  outputDir: "out/results",
  // BASELINES=<folder> compares with other baselines, such as pictures of a local browser that are not committed.
  snapshotPathTemplate: `${base}/{arg}-{projectName}{ext}`,
  // A missing baseline is written and its test fails; UPDATE_BASELINES=1 writes each missing or changed one and passes.
  updateSnapshots: process.env.UPDATE_BASELINES ? "changed" : "missing",
  // No pixel may change: the baselines come from the same browser and fonts as the run, and a story page is large, so
  // a ratio such as the Dashboard's 0.2 % lets a changed word through. `threshold` still allows a small shift of color.
  expect: {
    toHaveScreenshot: { animations: "disabled", caret: "hide", maxDiffPixels: 0 },
    toMatchSnapshot: { maxDiffPixels: 0 },
  },
  projects: [
    { name: "1440", ...stories, use: { viewport: { width: 1440, height: 900 } } },
    { name: "390", ...stories, use: { viewport: { width: 390, height: 844 } } },
    { name: "progress-1440", ...progress, use: { viewport: { width: 1440, height: 900 } } },
    { name: "progress-390", ...progress, use: { viewport: { width: 390, height: 844 } } },
    { name: "controls-1440", ...controls, use: { viewport: { width: 1440, height: 900 } } },
    { name: "controls-390", ...controls, use: { viewport: { width: 390, height: 844 } } },
    { name: "start-1440", ...start, use: { viewport: { width: 1440, height: 900 } } },
    { name: "start-390", ...start, use: { viewport: { width: 390, height: 844 } } },
    { name: "start-menu-1440", ...startMenu, use: { viewport: { width: 1440, height: 900 }, contextOptions: { reducedMotion: "no-preference" } } },
    { name: "start-menu-390", ...startMenu, use: { viewport: { width: 390, height: 844 }, contextOptions: { reducedMotion: "no-preference" } } },
    { name: "side-menu-1440", ...sideMenu, use: { viewport: { width: 1440, height: 900 }, contextOptions: { reducedMotion: "no-preference" } } },
    { name: "side-menu-390", ...sideMenu, use: { viewport: { width: 390, height: 844 }, contextOptions: { reducedMotion: "no-preference" } } },
    { name: "status-pill-1440", ...statusPill, use: { viewport: { width: 1440, height: 900 }, contextOptions: { reducedMotion: "no-preference" } } },
    { name: "status-pill-390", ...statusPill, use: { viewport: { width: 390, height: 844 }, contextOptions: { reducedMotion: "no-preference" } } },
    { name: "progress-top-1440", ...progressTop, use: { viewport: { width: 1440, height: 900 } } },
    { name: "progress-top-390", ...progressTop, use: { viewport: { width: 390, height: 844 } } },
    { name: "progress-motion", ...progressMotion, use: { viewport: { width: 1440, height: 900 }, contextOptions: { reducedMotion: "no-preference" } } },
    { name: "progress-motion-390", ...progressMotion, use: { viewport: { width: 390, height: 844 }, contextOptions: { reducedMotion: "no-preference" } } },
    // The browser asks for reduced motion: the spec proves it, and that nothing moves (conductor#569).
    { name: "progress-motion-reduced", ...progressMotion, use: { viewport: { width: 1440, height: 900 }, contextOptions: { reducedMotion: "reduce" } } },
    { name: "lane-slide-1440", ...laneSlide, use: { viewport: { width: 1440, height: 900 }, contextOptions: { reducedMotion: "no-preference" } } },
    { name: "lane-slide-390", ...laneSlide, use: { viewport: { width: 390, height: 844 }, contextOptions: { reducedMotion: "no-preference" } } },
    { name: "lane-slide-reduced", ...laneSlide, use: { viewport: { width: 1440, height: 900 }, contextOptions: { reducedMotion: "reduce" } } },
    { name: "measure-info-1440", ...measureInfo, use: { viewport: { width: 1440, height: 900 } } },
    { name: "measure-info-390", ...measureInfo, use: { viewport: { width: 390, height: 844 } } },
    { name: "milestone-bars-1440", ...milestoneBars, use: { viewport: { width: 1440, height: 900 } } },
    { name: "milestone-bars-390", ...milestoneBars, use: { viewport: { width: 390, height: 844 } } },
    { name: "still-open-1440", ...stillOpen, use: { viewport: { width: 1440, height: 900 } } },
    { name: "still-open-390", ...stillOpen, use: { viewport: { width: 390, height: 844 } } },
    { name: "favicon-light", ...favicon, use: { colorScheme: "light" } },
    // Playwright Test takes reducedMotion only in contextOptions; landing.spec.mjs proves the browser asks for it.
    { name: "landing-1440", ...landing, use: { viewport: { width: 1440, height: 900 }, contextOptions: { reducedMotion: "reduce" } } },
    { name: "landing-390", ...landing, use: { viewport: { width: 390, height: 844 }, contextOptions: { reducedMotion: "reduce" } } },
    // Only the tests that need a browser that allows motion (conductor#774).
    { name: "landing-motion-1440", ...landing, grep: /@motion/, use: { viewport: { width: 1440, height: 900 }, contextOptions: { reducedMotion: "no-preference" } } },
    { name: "landing-motion-390", ...landing, grep: /@motion/, use: { viewport: { width: 390, height: 844 }, contextOptions: { reducedMotion: "no-preference" } } },
  ],
  use: {
    // Motion off, so pictures are stable (the theme honours it).
    reducedMotion: "reduce",
    colorScheme: "dark",
    locale: "en-US",
    timezoneId: "UTC",
    deviceScaleFactor: 1,
    launchOptions,
  },
})
