const assert = require("node:assert/strict")
const { readFileSync } = require("node:fs")
const { join } = require("node:path")
const { test } = require("node:test")
const vm = require("node:vm")

const source = readFileSync(join(__dirname, "../app/javascript/controllers/mobile_featured_scroll_controller.js"), "utf8")
  .replace(/^import .*$/gm, "")
  .replace("export default class extends Controller", "class MobileFeaturedScroll extends Controller")
let mobile = true
let frame
let cancelled
const calls = []
const MobileFeaturedScroll = vm.runInNewContext(`${source}\nMobileFeaturedScroll`, {
  Controller: class {},
  window: {
    matchMedia: () => ({ matches: mobile }),
    scrollY: 200,
    scrollTo: (options) => calls.push(options)
  },
  document: { documentElement: {} },
  getComputedStyle: () => ({ getPropertyValue: () => "70px" }),
  requestAnimationFrame: (callback) => { frame = callback; return 4 },
  cancelAnimationFrame: (id) => { cancelled = id }
})

function connect(game) {
  calls.length = 0
  frame = null
  const controller = new MobileFeaturedScroll()
  controller.element = { isConnected: true, querySelector: () => game }
  controller.connect()
  if (frame) frame()
  return controller
}

test("mobile connects once and scrolls the featured game below the navbar", () => {
  const controller = connect({ hidden: false, classList: { contains: () => false }, getBoundingClientRect: () => ({ top: 300 }) })
  assert.equal(calls.length, 1)
  assert.equal(calls[0].top, 430)
  assert.equal(calls[0].behavior, "instant")
  controller.disconnect()
  assert.equal(cancelled, 4)
})

test("desktop and missing or filtered featured games do not scroll", () => {
  mobile = false
  connect({ hidden: false, classList: { contains: () => false } })
  assert.equal(frame, null)
  mobile = true
  connect(null)
  assert.equal(calls.length, 0)
  connect({ hidden: true })
  assert.equal(calls.length, 0)
  connect({ hidden: false, classList: { contains: (name) => name === "hidden" } })
  assert.equal(calls.length, 0)
})
