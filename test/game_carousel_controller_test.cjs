const assert = require("node:assert/strict")
const { readFileSync } = require("node:fs")
const { join } = require("node:path")
const { test } = require("node:test")
const vm = require("node:vm")

const source = readFileSync(join(__dirname, "../app/javascript/controllers/game_carousel_controller.js"), "utf8")
  .replace(/^import .*$/gm, "")
  .replace("export default class extends Controller", "class GameCarousel extends Controller")

let reducedMotion = false
const GameCarousel = vm.runInNewContext(`${source}\nGameCarousel`, {
  Controller: class {},
  getComputedStyle: () => ({ columnGap: "16px", paddingLeft: "48px" }),
  window: { matchMedia: () => ({ matches: reducedMotion }) }
})

test("empty scoreboard carousel disconnects without control targets", () => {
  const carousel = new GameCarousel()
  carousel.hasTrackTarget = false
  carousel.hasPreviousTarget = false
  carousel.hasNextTarget = false
  Object.defineProperties(carousel, {
    previousTarget: { get: () => { throw new Error("Missing previous target") } },
    nextTarget: { get: () => { throw new Error("Missing next target") } }
  })

  carousel.connect()
  assert.doesNotThrow(() => carousel.disconnect())
})

test("scoreboard arrows scroll by one card and gap without snapping to a slide", () => {
  const calls = []
  const carousel = new GameCarousel()
  carousel.trackTarget = {
    firstElementChild: { getBoundingClientRect: () => ({ width: 320 }) },
    scrollBy: (options) => calls.push(options)
  }

  reducedMotion = false
  carousel.next()
  carousel.previous()
  reducedMotion = true
  carousel.next()

  assert.deepEqual(Array.from(calls, (call) => ({ ...call })), [
    { left: 336, behavior: "smooth" },
    { left: -336, behavior: "smooth" },
    { left: 336, behavior: "instant" }
  ])
})

test("featured positioning still scrolls directly to its slide", () => {
  const calls = []
  const carousel = new GameCarousel()
  carousel.trackTarget = {
    scrollLeft: 100,
    getBoundingClientRect: () => ({ left: 20 }),
    scrollTo: (options) => calls.push(options)
  }

  carousel.scrollToSlide({ getBoundingClientRect: () => ({ left: 400 }) }, "instant")

  assert.deepEqual({ ...calls[0] }, { left: 432, behavior: "instant" })
})

test("refresh clears stale context when a live game becomes upcoming", () => {
  const carousel = new GameCarousel()
  const card = { id: "game_1", dataset: { scoreboardStatus: "live", scoreboardKickoff: "2026-01-01T00:00:00Z" } }
  const slide = {
    dataset: { featured: "true" },
    querySelector: () => card
  }
  carousel.slideTargets = [slide]
  carousel.trackTarget = { children: [slide] }
  carousel.hasContextTarget = true
  carousel.contextTarget = { textContent: "Live now · following the first kickoff" }

  card.dataset.scoreboardStatus = "upcoming"
  carousel.refresh()

  assert.equal(slide.dataset.featured, "false")
  assert.equal(carousel.contextTarget.textContent, "Next up · your bowl season at a glance")
})
