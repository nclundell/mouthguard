const assert = require("node:assert/strict")
const { readFileSync } = require("node:fs")
const { join } = require("node:path")
const { test } = require("node:test")
const vm = require("node:vm")

const frames = []
const source = readFileSync(join(__dirname, "../app/javascript/controllers/game_carousel_controller.js"), "utf8")
  .replace(/^import .*$/gm, "")
  .replace("export default class extends Controller", "class GameCarousel extends Controller")
const GameCarousel = vm.runInNewContext(`${source}\nGameCarousel`, {
  Controller: class {},
  Date,
  getComputedStyle: () => ({ paddingLeft: "48px" }),
  requestAnimationFrame: (callback) => frames.push(callback),
  MutationObserver: class { observe() {} disconnect() {} }
})

function slide(id, status, kickoff, left) {
  return {
    dataset: { featured: "false" },
    querySelector: () => ({ id: `game_${id}`, dataset: { scoreboardStatus: status, scoreboardKickoff: kickoff } }),
    getBoundingClientRect: () => ({ left })
  }
}

function connect(slides) {
  frames.length = 0
  const calls = []
  const track = {
    children: slides, scrollLeft: 100,
    getBoundingClientRect: () => ({ left: 20 }),
    scrollTo: (options) => calls.push(options)
  }
  const control = { classList: { replace() {} } }
  const carousel = new GameCarousel()
  carousel.element = { isConnected: true }
  carousel.trackTarget = track
  carousel.hasTrackTarget = true
  carousel.slideTargets = slides
  carousel.previousTarget = control
  carousel.nextTarget = control
  carousel.contextTarget = { textContent: "" }
  carousel.hasContextTarget = true
  carousel.connect()
  for (const frame of frames) frame()
  carousel.disconnect()
  return { slides, calls, context: carousel.contextTarget.textContent }
}

test("scoreboard connects to earliest live even with an earlier final", () => {
  const result = connect([
    slide(1, "final", "2026-01-01T00:00:00Z", 100),
    slide(2, "live", "2026-01-02T00:00:00Z", 400),
    slide(3, "live", "2026-01-03T00:00:00Z", 700)
  ])
  assert.deepEqual(result.slides.map((item) => item.dataset.featured), ["false", "true", "false"])
  assert.deepEqual({ ...result.calls[0] }, { left: 432, behavior: "instant" })
  assert.match(result.context, /Live now/)
})

test("scoreboard connects to latest finished kickoff ahead of upcoming games", () => {
  const result = connect([
    slide(1, "final", "2026-01-01T00:00:00Z", 100),
    slide(2, "final", "2026-01-02T00:00:00Z", 400),
    slide(3, "upcoming", "2026-01-03T00:00:00Z", 700)
  ])
  assert.deepEqual(result.slides.map((item) => item.dataset.featured), ["false", "true", "false"])
  assert.deepEqual({ ...result.calls[0] }, { left: 432, behavior: "instant" })
  assert.equal(result.context, "Latest results")
})

test("scoreboard leaves upcoming-only slate at its default scroll position", () => {
  const result = connect([
    slide(1, "upcoming", "2026-01-01T00:00:00Z", 100),
    slide(2, "upcoming", null, 400)
  ])
  assert.deepEqual(result.slides.map((item) => item.dataset.featured), ["false", "false"])
  assert.equal(result.calls.length, 0)
  assert.equal(frames.length, 0)
})
