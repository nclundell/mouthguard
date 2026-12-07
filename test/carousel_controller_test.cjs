const assert = require("node:assert/strict")
const { readFileSync } = require("node:fs")
const { join } = require("node:path")
const { test } = require("node:test")
const vm = require("node:vm")

const source = readFileSync(join(__dirname, "../app/javascript/controllers/carousel_controller.js"), "utf8")
  .replace(/^import .*$/gm, "")
  .replace("export default class extends Controller", "class Carousel extends Controller")

let reducedMotion = false
const observers = { resize: [], mutation: [] }
const frames = []
const Carousel = vm.runInNewContext(`${source}\nCarousel`, {
  Controller: class {},
  getComputedStyle: () => ({ columnGap: "16px", paddingLeft: "48px" }),
  window: { matchMedia: () => ({ matches: reducedMotion }) },
  requestAnimationFrame: (callback) => frames.push(callback),
  ResizeObserver: class {
    constructor(callback) { this.callback = callback; observers.resize.push(this) }
    observe() {}
    disconnect() { this.disconnected = true }
  },
  MutationObserver: class {
    constructor(callback) { this.callback = callback; observers.mutation.push(this) }
    observe() {}
    disconnect() { this.disconnected = true }
  }
})

test("shared controls reflect overflow, scroll ends, resizing, and track changes", () => {
  const listeners = new Map()
  const classes = () => {
    const values = new Set(["hidden"])
    return {
      values,
      toggle(name, active) { if (active) values.add(name); else values.delete(name) },
      replace(from, to) { values.delete(from); values.add(to) }
    }
  }
  const track = {
    children: [], scrollLeft: 0, scrollWidth: 300, clientWidth: 300,
    querySelector: () => null,
    addEventListener(name, callback) { listeners.set(name, callback) },
    removeEventListener(name, callback) { if (listeners.get(name) === callback) listeners.delete(name) }
  }
  const carousel = new Carousel()
  carousel.trackTarget = track
  carousel.slideTargets = []
  carousel.previousTarget = { classList: classes() }
  carousel.nextTarget = { classList: classes() }
  carousel.hasTrackTarget = carousel.hasPreviousTarget = carousel.hasNextTarget = true
  carousel.connect()
  const previous = carousel.previousTarget
  const next = carousel.nextTarget
  assert.equal(previous.classList.values.has("hidden"), true)
  assert.equal(next.classList.values.has("hidden"), true)
  assert.equal(previous.disabled, true)
  assert.equal(next.disabled, true)

  track.scrollWidth = 600
  observers.resize.at(-1).callback()
  assert.equal(previous.classList.values.has("flex"), true)
  assert.equal(next.classList.values.has("flex"), true)
  assert.equal(previous.disabled, true)
  assert.equal(next.disabled, false)

  track.scrollLeft = 150
  listeners.get("scroll")()
  assert.equal(previous.disabled, false)
  assert.equal(next.disabled, false)
  track.scrollLeft = 300
  listeners.get("scroll")()
  assert.equal(next.disabled, true)

  track.scrollWidth = 300
  observers.mutation.at(-1).callback([{ target: track }])
  assert.equal(previous.classList.values.has("hidden"), true)
  assert.equal(next.classList.values.has("hidden"), true)
  assert.equal(previous.disabled, true)
  assert.equal(next.disabled, true)

  carousel.disconnect()
  assert.equal(listeners.has("scroll"), false)
  assert.equal(observers.resize.at(-1).disconnected, true)
  assert.equal(observers.mutation.at(-1).disconnected, true)
})

test("shared carousel disconnects without control targets", () => {
  const carousel = new Carousel()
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

test("shared arrows scroll by one card and gap without snapping to a slide", () => {
  const calls = []
  const carousel = new Carousel()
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
  const carousel = new Carousel()
  carousel.trackTarget = {
    scrollLeft: 100,
    getBoundingClientRect: () => ({ left: 20 }),
    scrollTo: (options) => calls.push(options)
  }

  carousel.scrollToSlide({ getBoundingClientRect: () => ({ left: 400 }) }, "instant")

  assert.deepEqual({ ...calls[0] }, { left: 432, behavior: "instant" })
})

test("shared carousel initially positions the marked slide but not a detached one", () => {
  frames.length = 0
  const calls = []
  const slide = { dataset: { featured: "true" }, getBoundingClientRect: () => ({ left: 400 }) }
  const track = {
    scrollLeft: 100, scrollWidth: 600, clientWidth: 300,
    getBoundingClientRect: () => ({ left: 20 }),
    scrollTo: (options) => calls.push(options),
    addEventListener() {}, removeEventListener() {}
  }
  const button = { classList: { toggle() {}, replace() {} } }
  const carousel = new Carousel()
  carousel.trackTarget = track
  carousel.slideTargets = [slide]
  carousel.hasTrackTarget = carousel.hasSlideTarget = true
  carousel.hasPreviousTarget = carousel.hasNextTarget = true
  carousel.previousTarget = carousel.nextTarget = button
  carousel.element = { isConnected: true }
  carousel.connect()
  assert.equal(frames.length, 1)
  frames.shift()()
  assert.deepEqual({ ...calls[0] }, { left: 432, behavior: "instant" })
  carousel.disconnect()

  carousel.element.isConnected = false
  carousel.connect()
  frames.shift()()
  assert.equal(calls.length, 1)
  carousel.disconnect()
})
