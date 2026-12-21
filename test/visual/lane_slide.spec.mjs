// A new Lane card slides in (conductor#661): the Lane cards in front of a new card slide down and reveal it, and the
// cards in front of a merged card slide up and cover it, as item 1 of the approved mockup (designs/progress-motion.html)
// says. Each change also moves so when the page connects again after a break. Conductor deploys each new master
// commit, and the hand-over drops the socket of each open page. The new page process renders its frame with no data
// (conductor#603). Before this Card, the frame took the Lane stack away, and each card popped back in with no motion.
//
// test/features/conductor_661_test.exs runs the Engineers of its world, starts Conductor on a free port and a step
// server at STEP_URL, and runs each test by its name (--grep). A test changes the world with one POST to
// STEP_URL<step>: "start" (Conductor starts the Engineer of the next Card) and "merge" (Gitea merges the pull request
// of the oldest Card that is not on top). The test with "after a reconnect" drops the LiveView socket of the page, runs
// the step, and connects the page again. Each test records each animation (motion_record.mjs), and checks that the
// stack and each old card stay the same elements, so no card pops back in:
// - in the projects lane-slide-1440 and lane-slide-390, each slide has the duration and the curve of the mockup;
// - in the project lane-slide-reduced, the browser asks for reduced motion: nothing moves, and the page shows the new
//   state at once.
//
// Run from the repo root: `mix test --only e2e test/features/conductor_661_test.exs`.
import { test, expect } from "@playwright/test"
import {
  LANE, MOVERS, count, main, needsUrls, nothingMoves, onlyTransformAndOpacity, open, reducedMotion, settled, since, slides,
  step, tops,
} from "./motion_record.mjs"

test.beforeAll(needsUrls)

// A, the first Card of the world (conductor_661_test.exs), stays on top: no step merges it.
const TOP = "/progress?top=conductor%2341"
const CARDS = "#lanes-stack > article:not([data-leaving])"

const cardIds = (page) => page.locator(CARDS).evaluateAll((cards) => cards.map((card) => card.id))

// The page keeps each element of the stack in a list, and notes when the stack or an old card leaves the page.
const watch = (page) =>
  page.evaluate(() => {
    const stack = document.querySelector("#lanes-stack")
    window.kept = { stack, cards: [...stack.children], left: [] }
    new MutationObserver(() => {
      if (!stack.isConnected && !window.kept.left.includes("the stack")) window.kept.left.push("the stack")
    }).observe(document.querySelector("#progress-motion"), { childList: true, subtree: true })
  })

// The stack and each card of the list that the server still shows are the elements of before the change.
async function nothingPopped(page) {
  const kept = await page.evaluate(() => ({
    left: window.kept.left,
    stack: window.kept.stack === document.querySelector("#lanes-stack"),
    cards: window.kept.cards.filter((card) => document.getElementById(card.id)).every((card) => card.isConnected),
  }))
  expect(kept.left, "the stack stays on the page").toEqual([])
  expect(kept.stack, "the stack is the same element").toBe(true)
  expect(kept.cards, "each old card is the same element").toBe(true)
}

// Runs the step `name` while the page is connected, or while its socket is down, and then connects the page again.
async function change(page, name, reconnect) {
  if (!reconnect) return step(name)
  await page.evaluate(() => window.liveSocket.disconnect())
  await expect(main(page)).not.toHaveClass(/phx-connected/)
  await step(name)
  await page.evaluate(() => window.liveSocket.connect())
  await expect(main(page)).toHaveClass(/phx-connected/)
}

// The ids of `ids` whose top moved between `before` and `after`.
const movedOf = (ids, before, after) => ids.filter((id) => Math.abs(after[id] - before[id]) >= 0.5)

// Each element that moved slides, in 520 ms on the curve of the mockup, from where it showed.
function slid(animations, moved, before, after, direction) {
  for (const id of moved) {
    const [move] = slides(animations, id)
    expect(move, `${id} slides`).toBeTruthy()
    expect([move.duration, move.easing]).toEqual([520, LANE])
    expect(move.transforms[0], `${id} starts at its old place`).toMatch(direction === "down" ? /translateY\(-\d/ : /translateY\(\d/)
    if (direction === "down") expect(after[id]).toBeGreaterThan(before[id])
    else expect(after[id]).toBeLessThan(before[id])
  }
}

async function newCard(page, reconnect) {
  await open(page, TOP)
  const reduced = await reducedMotion(page)
  await settled(page)
  const ids = await cardIds(page)
  const before = await tops(page, MOVERS)
  await watch(page)
  const from = await count(page)

  await change(page, "start", reconnect)
  await expect(page.locator(CARDS)).toHaveCount(ids.length + 1)
  const fresh = (await cardIds(page)).find((id) => !ids.includes(id))
  await nothingPopped(page)

  if (reduced) return nothingMoves(page, from)

  const animations = await since(page, from)
  onlyTransformAndOpacity(animations)
  expect(animations.filter((a) => a.id === fresh && !a.roll), "the new card is just there: no slide and no flash").toEqual([])

  await settled(page)
  const after = await tops(page, MOVERS)
  const moved = movedOf(Object.keys(before), before, after)
  const cards = moved.filter((id) => ids.includes(id))
  expect(cards.length, "the cards in front of the new card move down").toBeGreaterThan(0)
  slid(animations, moved, before, after, "down")

  // The new card shows in the space that they leave: at the old place of the first card that moved.
  expect(Math.abs(after[fresh] - Math.min(...cards.map((id) => before[id])))).toBeLessThan(0.5)
}

test("a new Lane card slides in while the page is connected", async ({ page }) => {
  await newCard(page, false)
})

test("a new Lane card slides in after a reconnect", async ({ page }) => {
  await newCard(page, true)
})

test("a merged Lane card is covered after a reconnect", async ({ page }) => {
  await open(page, TOP)
  const reduced = await reducedMotion(page)
  await settled(page)
  const ids = await cardIds(page)
  const before = await tops(page, MOVERS)
  await watch(page)
  const from = await count(page)

  await change(page, "merge", true)
  await expect(page.locator(CARDS)).toHaveCount(ids.length - 1)
  const now = await cardIds(page)
  const merged = ids.find((id) => !now.includes(id))
  await nothingPopped(page)

  if (reduced) {
    await expect(page.locator("#lanes-stack > [data-leaving]")).toHaveCount(0)
    return nothingMoves(page, from)
  }

  const animations = await since(page, from)
  onlyTransformAndOpacity(animations)
  expect(animations.filter((a) => a.id === merged && !a.roll), "the merged card gets no fade and no slide").toEqual([])
  await settled(page)
  // The page removes the merged card only after every slide ended.
  await expect(page.locator("#lanes-stack > [data-leaving]")).toHaveCount(0)
  const after = await tops(page, MOVERS)
  const moved = movedOf(Object.keys(before).filter((id) => after[id] !== undefined), before, after)
  expect(moved.filter((id) => ids.includes(id)).length, "the cards in front of the merged card move up").toBeGreaterThan(0)
  slid(animations, moved, before, after, "up")
})
