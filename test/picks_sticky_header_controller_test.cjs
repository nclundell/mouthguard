const assert = require("node:assert/strict")
const { readFileSync } = require("node:fs")
const { join } = require("node:path")
const { test } = require("node:test")
const vm = require("node:vm")

const source = readFileSync(join(__dirname, "../app/javascript/controllers/picks_sticky_header_controller.js"), "utf8")
  .replace(/^import .*$/gm, "")
  .replace("export default class extends Controller", "class PicksStickyHeader extends Controller")

test("sticky picks header hides when the scroller cannot fit below the navbar", () => {
  let hidden
  const overlay = {
    style: {},
    classList: { toggle(_name, value) { hidden = value } },
    setAttribute() {},
    append() {},
    remove() {}
  }
  let navbarHeight = "88px"
  const document = { createElement: () => overlay, documentElement: {} }
  const getComputedStyle = () => ({ getPropertyValue: () => navbarHeight })
  const listeners = {}
  const window = {
    addEventListener(name, callback) { listeners[name] = callback },
    removeEventListener(name, callback) {
      assert.equal(listeners[name], callback)
      delete listeners[name]
    }
  }
  const ResizeObserver = class {
    observe() {}
    disconnect() {}
  }
  const PicksStickyHeader = vm.runInNewContext(`${source}\nPicksStickyHeader`,
    { Controller: class {}, document, window, ResizeObserver, getComputedStyle })
  const controller = new PicksStickyHeader()
  const header = {
    cloneNode: () => ({ removeAttribute() {}, append() {} }),
    querySelectorAll: () => [],
    getBoundingClientRect: () => ({ top: 89, bottom: 129, height: 40 })
  }
  controller.headerTarget = header
  controller.tableTarget = {
    cloneNode: () => ({ removeAttribute() {}, style: {}, append() {} }),
    getBoundingClientRect: () => ({ width: 500 })
  }
  controller.scrollerTarget = {
    addEventListener() {},
    removeEventListener() {},
    getBoundingClientRect: () => ({ left: 20, bottom: 100 }),
    clientLeft: 1, clientWidth: 300, scrollLeft: 0
  }
  controller.element = {
    append() {},
    addEventListener() {},
    removeEventListener() {},
    getClientRects: () => [{}]
  }

  controller.connect()

  assert.equal(overlay.className, "fixed z-30 hidden overflow-hidden")
  assert.equal(overlay.style.top, "var(--navbar-height, 76px)")
  assert.equal(controller.position().visible, false)
  controller.scrollerTarget.getBoundingClientRect = () => ({ left: 20, bottom: 129 })
  assert.equal(controller.position().visible, false)
  header.getBoundingClientRect = () => ({ top: 88, bottom: 128, height: 40 })
  controller.scrollerTarget.getBoundingClientRect = () => ({ left: 20, bottom: 128 })
  assert.equal(controller.position().visible, false)
  controller.scrollerTarget.getBoundingClientRect = () => ({ left: 20, bottom: 129 })
  assert.equal(controller.position().visible, true)
  navbarHeight = ""
  listeners["navbar:resize"]()
  assert.equal(hidden, true)
  header.getBoundingClientRect = () => ({ top: 77, bottom: 117, height: 40 })
  assert.equal(controller.position().visible, false)
  header.getBoundingClientRect = () => ({ top: 76, bottom: 116, height: 40 })
  listeners["navbar:resize"]()
  assert.equal(hidden, false)
  assert.equal(controller.position().visible, true)
  controller.scrollerTarget.getBoundingClientRect = () => ({ left: 20, bottom: 116 })
  assert.equal(controller.position().visible, false)
  controller.disconnect()
  assert.equal(listeners["navbar:resize"], undefined)
})

test("navbar height controller announces height changes", () => {
  const navbarSource = readFileSync(join(__dirname, "../app/javascript/controllers/navbar_height_controller.js"), "utf8")
    .replace(/^import .*$/gm, "")
    .replace("export default class extends Controller", "class NavbarHeight extends Controller")
  const events = []
  const properties = new Map()
  const document = {
    documentElement: {
      style: {
        setProperty(name, value) { properties.set(name, value) },
        removeProperty(name) { properties.delete(name) }
      }
    }
  }
  const window = { dispatchEvent(event) { events.push(event.type) } }
  const ResizeObserver = class {
    constructor(callback) { this.callback = callback }
    observe() {}
    disconnect() {}
  }
  const NavbarHeight = vm.runInNewContext(`${navbarSource}\nNavbarHeight`,
    { Controller: class {}, document, window, Event, ResizeObserver })
  const navbar = new NavbarHeight()
  let height = 88
  navbar.element = { getBoundingClientRect: () => ({ height }) }
  navbar.connect()
  assert.equal(properties.get("--navbar-height"), "88px")
  height = 96
  navbar.resizeObserver.callback()
  assert.equal(properties.get("--navbar-height"), "96px")
  assert.deepEqual(events, ["navbar:resize", "navbar:resize"])
})
