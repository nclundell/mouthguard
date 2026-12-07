const assert = require("node:assert/strict")
const { readFileSync } = require("node:fs")
const { join } = require("node:path")
const { test } = require("node:test")
const vm = require("node:vm")

const frames = []
const source = readFileSync(join(__dirname, "../app/javascript/controllers/scoreboard_controller.js"), "utf8")
  .replace(/^import .*$/gm, "")
  .replace("export default class extends Controller", "class Scoreboard extends Controller")
const Scoreboard = vm.runInNewContext(`${source}\nScoreboard`, {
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
  const carousel = new Scoreboard()
  carousel.element = { isConnected: true }
  carousel.trackTarget = track
  carousel.hasTrackTarget = true
  carousel.slideTargets = slides
  carousel.contextTarget = { textContent: "" }
  carousel.hasContextTarget = true
  carousel.connect()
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
  assert.match(result.context, /Live now/)
})

test("scoreboard connects to latest finished kickoff ahead of upcoming games", () => {
  const result = connect([
    slide(1, "final", "2026-01-01T00:00:00Z", 100),
    slide(2, "final", "2026-01-02T00:00:00Z", 400),
    slide(3, "upcoming", "2026-01-03T00:00:00Z", 700)
  ])
  assert.deepEqual(result.slides.map((item) => item.dataset.featured), ["false", "true", "false"])
  assert.equal(result.context, "Latest results")
})

test("scoreboard leaves upcoming-only slate at its default scroll position", () => {
  const result = connect([
    slide(1, "upcoming", "2026-01-01T00:00:00Z", 100),
    slide(2, "upcoming", null, 400)
  ])
  assert.deepEqual(result.slides.map((item) => item.dataset.featured), ["false", "false"])
  assert.equal(result.calls.length, 0)
})

test("scoreboard refresh clears stale context when a live game becomes upcoming", () => {
  const item = slide(1, "live", "2026-01-01T00:00:00Z", 100)
  const card = item.querySelector()
  item.querySelector = () => card
  const controller = new Scoreboard()
  controller.trackTarget = { children: [item] }
  controller.slideTargets = [item]
  controller.hasContextTarget = true
  controller.contextTarget = { textContent: "Live now" }
  card.dataset.scoreboardStatus = "upcoming"
  controller.refresh()
  assert.equal(item.dataset.featured, "false")
  assert.equal(controller.contextTarget.textContent, "Next up · your bowl season at a glance")
})
