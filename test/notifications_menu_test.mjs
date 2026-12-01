import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import test from "node:test"

const source = readFileSync(new URL("../app/javascript/controllers/notifications_menu_controller.js", import.meta.url), "utf8")
const MenuController = new Function("Controller", source
  .replace('import { Controller } from "@hotwired/stimulus"', "")
  .replace("export default class", "return class"))(class {})

function menu(open, keys = ["summary", "open-1", "dismiss-1", "view-all"]) {
  const controls = keys.map((key) => ({
    dataset: { notificationFocus: key },
    closest() { return this },
    focus() { globalThis.document.activeElement = this }
  }))
  return {
    id: "notifications_menu",
    open,
    controls,
    contains(element) { return controls.includes(element) },
    querySelectorAll() { return controls },
    querySelector() { return controls[0] }
  }
}

async function refresh({ open, focus, replacementKeys, refresh = true }) {
  const old = menu(open)
  const replacement = menu(false, replacementKeys)
  let current = old
  globalThis.document = {
    activeElement: old.controls.find((control) => control.dataset.notificationFocus === focus),
    getElementById() { return current }
  }
  const event = {
    target: {
      getAttribute(name) { return { action: "replace", target: "notifications_menu" }[name] },
      hasAttribute(name) { return refresh && name === "data-notification-refresh" }
    },
    detail: { render: async () => { current = replacement } }
  }
  const controller = new MenuController()
  controller.element = old
  controller.beforeStreamRender(event)
  await event.detail.render(event.target)
  return { replacement, focused: document.activeElement }
}

test("live update retains an open menu and its focused stable action", async () => {
  const { replacement, focused } = await refresh({ open: true, focus: "dismiss-1" })
  assert.equal(replacement.open, true)
  assert.equal(focused, replacement.controls[2])
})

test("live update leaves closed menu closed and restores summary focus", async () => {
  const { replacement, focused } = await refresh({ open: false, focus: "summary" })
  assert.equal(replacement.open, false)
  assert.equal(focused, replacement.controls[0])
})

test("removed focused action falls back to the bell summary", async () => {
  const { replacement, focused } = await refresh({
    open: true, focus: "dismiss-1", replacementKeys: ["summary", "view-all"]
  })
  assert.equal(replacement.open, true)
  assert.equal(focused, replacement.controls[0])
})

test("non-broadcast replacements retain their explicit server open state", async () => {
  const { replacement } = await refresh({ open: true, refresh: false })
  assert.equal(replacement.open, false)
})
