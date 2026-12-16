const assert = require("node:assert/strict")
const { readFileSync } = require("node:fs")
const { join } = require("node:path")
const { test } = require("node:test")
const vm = require("node:vm")

const frames = []
const mutations = []
const source = readFileSync(join(__dirname, "../app/javascript/controllers/threads_featured_controller.js"), "utf8")
  .replace(/^import .*$/gm, "")
  .replace("export default class extends Controller", "class ThreadsFeatured extends Controller")
const ThreadsFeatured = vm.runInNewContext(`${source}\nThreadsFeatured`, {
  Controller: class {},
  getComputedStyle: () => ({ paddingLeft: "48px", columnGap: "12px" }),
  requestAnimationFrame: (callback) => frames.push(callback),
  ResizeObserver: class { observe() {} disconnect() {} },
  MutationObserver: class {
    constructor(callback) { mutations.push(callback) }
    observe() {}
    disconnect() {}
  },
  window: { matchMedia: () => ({ matches: true }) }
})

function carousel(featured) {
  const calls = []
  const card = { getBoundingClientRect: () => ({ left: 400, width: 250 }) }
  const track = {
    scrollLeft: 100, scrollWidth: 800, clientWidth: 300,
    firstElementChild: card,
    querySelector: () => featured ? card : null,
    getBoundingClientRect: () => ({ left: 20 }),
    scrollTo: (options) => calls.push(options),
    scrollBy: (options) => calls.push(options),
    addEventListener() {}, removeEventListener() {}
  }
  const control = { classList: { toggle() {}, replace() {} } }
  const controller = new ThreadsFeatured()
  controller.trackTarget = track
  controller.element = { isConnected: true }
  return { controller, calls }
}

test("Threads reselects the earliest live game after a broadcast replaces the featured card", () => {
  const { controller } = carousel(false)
  const earlier = { id: "threads_game_1", dataset: { gameStatus: "live", gameKickoff: "2026-01-01T12:00:00Z", featured: "true" } }
  const later = { id: "threads_game_2", dataset: { gameStatus: "live", gameKickoff: "2026-01-01T13:00:00Z", featured: "false" } }
  const cards = [earlier, later]
  controller.trackTarget.querySelectorAll = () => cards
  controller.connect()
  cards[0] = { id: earlier.id, dataset: { ...earlier.dataset, featured: "false" } }
  mutations.at(-1)()
  assert.equal(cards[0].dataset.featured, "true")
  assert.equal(later.dataset.featured, "false")

  cards[0].dataset.gameStatus = "final"
  mutations.at(-1)()
  assert.equal(cards[0].dataset.featured, "false")
  assert.equal(later.dataset.featured, "true")
  controller.disconnect()
})

test("Threads features the latest scheduled final without changing chronological card order", () => {
  const { controller } = carousel(false)
  const cards = [
    { id: "threads_game_1", dataset: { gameStatus: "final", gameKickoff: "2026-01-01T12:00:00Z" } },
    { id: "threads_game_2", dataset: { gameStatus: "final", gameKickoff: "2026-01-02T12:00:00Z" } },
    { id: "threads_game_3", dataset: { gameStatus: "upcoming", gameKickoff: "2026-01-04T12:00:00Z" } },
    { id: "threads_game_4", dataset: { gameStatus: "final" } }
  ]
  controller.trackTarget.querySelectorAll = () => cards
  controller.connect()
  mutations.at(-1)()
  assert.deepEqual(cards.map((card) => card.id), ["threads_game_1", "threads_game_2", "threads_game_3", "threads_game_4"])
  assert.deepEqual(cards.map((card) => card.dataset.featured), ["false", "true", "false", "false"])

  cards[1] = { id: "threads_game_2", dataset: { gameStatus: "live", gameKickoff: "2026-01-02T12:00:00Z" } }
  cards[2] = { id: "threads_game_3", dataset: { gameStatus: "live", gameKickoff: "2026-01-04T12:00:00Z" } }
  mutations.at(-1)()
  assert.deepEqual(cards.map((card) => card.dataset.featured), ["false", "true", "false", "false"])

  cards[1].dataset.gameStatus = "upcoming"
  cards[2].dataset.gameStatus = "upcoming"
  cards[0].dataset.gameStatus = "upcoming"
  cards[3].dataset.gameStatus = "upcoming"
  mutations.at(-1)()
  assert.deepEqual(cards.map((card) => card.dataset.featured), ["false", "false", "false", "false"])
  controller.disconnect()
})

test("Threads features the highest id when finals have no kickoff", () => {
  const { controller } = carousel(false)
  const cards = [
    { id: "threads_game_10", dataset: { gameStatus: "final" } },
    { id: "threads_game_2", dataset: { gameStatus: "final" } },
    { id: "threads_game_3", dataset: { gameStatus: "upcoming" } }
  ]
  controller.trackTarget.querySelectorAll = () => cards
  controller.refreshFeatured()
  assert.deepEqual(cards.map((card) => card.dataset.featured), ["true", "false", "false"])
})
