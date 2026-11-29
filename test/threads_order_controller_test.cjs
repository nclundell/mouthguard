const assert = require("node:assert/strict")
const { readFileSync } = require("node:fs")
const { join } = require("node:path")
const { test } = require("node:test")
const vm = require("node:vm")

const listeners = new Map()
let requested = []
let patchRequests = []
let fragments = []
let fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
let unreadIds = []
let unreadReply = null
let notificationMenu = null
let navigatedTo = null
let mentionObservers = []
let anchoredComment = null
const controllerWindow = { location: { href: "https://example.test/threads", assign(url) { navigatedTo = url } },
  matchMedia: () => ({ matches: false, addEventListener() {}, removeEventListener() {} }) }
const source = readFileSync(join(__dirname, "../app/javascript/controllers/threads_order_controller.js"), "utf8")
  .replace(/^import .*$/gm, "")
  .replace("export default class extends Controller", "class ThreadsOrder extends Controller")
const ThreadsOrder = vm.runInNewContext(`${source}\nThreadsOrder`, {
  Controller: class {},
  URL,
  setTimeout,
  clearTimeout,
  fetch: async (url, options) => {
    if (options?.method === "PATCH") patchRequests.push({ url, options })
    else requested.push(url)
    if (String(url).includes("/comment_mentions/unread")) {
      return unreadReply ? unreadReply() : { ok: true, redirected: false, json: async () => unreadIds }
    }
    return fetchReply()
  },
  DOMParser: class { parseFromString() { return fragments.shift() } },
  getComputedStyle: (feed) => ({ overflowY: feed.overflowY }),
  document: {
    querySelector: (selector) => selector === "[data-notifications-menu]" ? notificationMenu : { content: "csrf-token" },
    getElementById: (id) => anchoredComment?.id === id ? anchoredComment : null,
    addEventListener: (name, callback) => listeners.set(name, callback),
    removeEventListener: (name, callback) => {
      if (listeners.get(name) === callback) listeners.delete(name)
    }
  },
  window: controllerWindow,
  MutationObserver: class { observe() {} disconnect() {} },
  IntersectionObserver: class {
    constructor(callback) { this.callback = callback; this.observed = new Set(); mentionObservers.push(this) }
    observe(item) { this.observed.add(item) }
    unobserve(item) { this.observed.delete(item) }
    disconnect() { this.observed.clear() }
    intersect(item, isIntersecting) { return this.callback([{ target: item, isIntersecting }]) }
  },
  ResizeObserver: class { observe() {} unobserve() {} disconnect() {} }
})
ThreadsOrder.prototype.unreadUrlValue = "/comment_mentions/unread"

function feed(maxScroll, overflowY = "auto") {
  let top = 0
  return {
    scrollHeight: maxScroll + 100, clientHeight: 100, overflowY,
    querySelector: () => null,
    get scrollTop() { return top },
    set scrollTop(value) { top = Math.min(this.scrollHeight - this.clientHeight, value) }
  }
}

function pageOne(scrollTop = 0) {
  const messages = feed(300)
  messages.scrollTop = scrollTop
  messages.dataset = {}
  messages.setAttribute = (name) => { messages[name] = "" }
  messages.removeAttribute = (name) => { delete messages[name] }
  messages.addEventListener = () => {}
  messages.removeEventListener = () => {}
  messages.querySelector = (selector) => selector === ".threads-list" ? list : null
  const list = { dataset: {}, children: [], querySelectorAll: () => list.children.filter((item) => item.dataset.commentId) }
  const composer = {}
  const section = {
    dataset: {},
    querySelector: (selector) => selector === ".threads-feed" ? messages : composer
  }
  return { section, messages, list }
}

test("only recipient unread comments become read on intersection, including live additions", async () => {
  patchRequests = []
  mentionObservers = []
  unreadIds = [10, 11]
  const { section, list } = pageOne()
  const first = { dataset: { commentId: "10" } }
  const unrelated = { dataset: { commentId: "12" } }
  list.children.push(first, unrelated)
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.unreadUrlValue = "/comment_mentions/unread"
  controller.element = section
  controller.connect()
  await new Promise((resolve) => setImmediate(resolve))
  const observer = mentionObservers.at(-1)
  assert.equal(observer.observed.has(first), true)
  assert.equal(observer.observed.has(unrelated), false)
  assert.equal(patchRequests.length, 0, "loaded comments must remain unread")

  const later = { dataset: { commentId: "11" } }
  list.children.unshift(later)
  controller.sync() // MutationObserver runs when a broadcast replaces the feed.
  await new Promise((resolve) => setImmediate(resolve))
  assert.equal(observer.observed.has(later), true)
  await observer.intersect(later, false)
  assert.equal(patchRequests.length, 0)
  await observer.intersect(first, true)
  assert.equal(patchRequests.length, 1)
  assert.equal(patchRequests[0].url, "/comment_mentions/10/read")
  assert.equal(patchRequests[0].options.method, "PATCH")
  assert.equal(patchRequests[0].options.headers["X-CSRF-Token"], "csrf-token")
  await new Promise((resolve) => setImmediate(resolve))
  assert.equal(observer.observed.has(first), false)
  await observer.intersect(later, true)
  assert.equal(patchRequests.length, 2)
  await observer.intersect(first, true)
  assert.equal(patchRequests.length, 2)
  controller.disconnect()
  assert.equal(observer.observed.size, 0)
})

test("reading a visible mention updates the bell and matching dropdown item without navigation", async () => {
  unreadIds = [10]
  patchRequests = []
  navigatedTo = null
  const badge = { textContent: "2" }
  const status = { removed: false, remove() { this.removed = true } }
  const otherStatus = { removed: false, remove() { this.removed = true } }
  const rowLink = { href: "/notifications/10/open" }
  const dismiss = { ariaLabel: "Dismiss notification from sender" }
  const matching = { dataset: { notificationCommentId: "10" },
    querySelector: (selector) => selector === "[data-notification-unread]" && !status.removed ? status : null,
    querySelectorAll: (selector) => selector === "a, form button" ? [rowLink, dismiss] : [] }
  const other = { dataset: { notificationCommentId: "11" },
    querySelector: () => otherStatus }
  const summary = { label: "Notifications, 2 unread", setAttribute(name, value) { this.label = value } }
  notificationMenu = { dataset: { unreadCount: "2" },
    querySelector: (selector) => selector === "summary" ? summary : badge,
    querySelectorAll: () => [matching, other] }
  const { section, list } = pageOne()
  const comment = { dataset: { commentId: "10" } }
  list.children.push(comment)
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.element = section
  try {
    controller.connect()
    await new Promise((resolve) => setImmediate(resolve))
    await mentionObservers.at(-1).intersect(comment, true)
    await new Promise((resolve) => setImmediate(resolve))
    assert.equal(notificationMenu.dataset.unreadCount, "1")
    assert.equal(summary.label, "Notifications, 1 unread")
    assert.equal(badge.textContent, "1")
    assert.equal(status.removed, true)
    assert.equal(otherStatus.removed, false)
    assert.equal(navigatedTo, null)
    assert.equal(matching.dataset.notificationCommentId, "10")
    assert.equal(matching.querySelector("[data-notification-unread]"), null)
    assert.deepEqual(matching.querySelectorAll("a, form button"), [rowLink, dismiss],
      "row link and dismiss button remain")
  } finally {
    controller.disconnect()
    notificationMenu = null
  }
})

test("a read response after Turbo navigation does not change the new page's notifications", async () => {
  patchRequests = []
  unreadIds = [10]
  const { section, list } = pageOne()
  const comment = { dataset: { commentId: "10" } }
  list.children.push(comment)
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.element = section
  let resolveFetch
  fetchReply = () => new Promise((resolve) => { resolveFetch = resolve })
  try {
    controller.connect()
    await new Promise((resolve) => setImmediate(resolve))
    mentionObservers.at(-1).intersect(comment, true)
    await new Promise((resolve) => setImmediate(resolve))
    assert.equal(patchRequests.length, 1)

    controller.disconnect()
    const status = { removed: false, remove() { this.removed = true } }
    const item = { dataset: { notificationCommentId: "10" },
      querySelector: () => status }
    const badge = { textContent: "2" }
    const summary = { label: "Notifications, 2 unread", setAttribute(name, value) { this.label = value } }
    notificationMenu = { dataset: { unreadCount: "2" },
      querySelector: (selector) => selector === "summary" ? summary : badge,
      querySelectorAll: () => [item] }
    resolveFetch({ ok: true, redirected: false })
    await new Promise((resolve) => setImmediate(resolve))

    assert.equal(notificationMenu.dataset.unreadCount, "2")
    assert.equal(summary.label, "Notifications, 2 unread")
    assert.equal(badge.textContent, "2")
    assert.equal(status.removed, false)
  } finally {
    controller.disconnect()
    notificationMenu = null
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
  }
})

test("a read response from an earlier connection cannot change the reconnected page", async () => {
  patchRequests = []
  unreadIds = [10]
  const { section, list } = pageOne()
  const comment = { dataset: { commentId: "10" } }
  list.children.push(comment)
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.element = section
  const resolvers = []
  fetchReply = () => new Promise((resolve) => { resolvers.push(resolve) })
  const status = { removed: false, remove() { this.removed = true } }
  const item = { dataset: { notificationCommentId: "10" }, querySelector: () => status }
  const badge = { textContent: "2" }
  const summary = { label: "Notifications, 2 unread", setAttribute(name, value) { this.label = value } }
  notificationMenu = { dataset: { unreadCount: "2" },
    querySelector: (selector) => selector === "summary" ? summary : badge,
    querySelectorAll: () => [item] }
  try {
    controller.connect()
    await new Promise((resolve) => setImmediate(resolve))
    mentionObservers.at(-1).intersect(comment, true)
    await new Promise((resolve) => setImmediate(resolve))
    assert.equal(patchRequests.length, 1)

    controller.disconnect()
    controller.connect()
    await new Promise((resolve) => setImmediate(resolve))
    mentionObservers.at(-1).intersect(comment, true)
    await new Promise((resolve) => setImmediate(resolve))
    assert.equal(patchRequests.length, 2)

    resolvers[0]({ ok: true, redirected: false })
    await new Promise((resolve) => setImmediate(resolve))
    assert.equal(notificationMenu.dataset.unreadCount, "2")
    assert.equal(summary.label, "Notifications, 2 unread")
    assert.equal(badge.textContent, "2")
    assert.equal(status.removed, false)
    assert.equal(controller.pendingMentions.has("10"), true, "old cleanup must not clear the new request")

    resolvers[1]({ ok: true, redirected: false })
    await new Promise((resolve) => setImmediate(resolve))
    assert.equal(notificationMenu.dataset.unreadCount, "1")
    assert.equal(status.removed, true)
  } finally {
    controller.disconnect()
    notificationMenu = null
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
  }
})

test("an unread candidate response from an earlier connection cannot observe the reconnected page", async () => {
  const { section, list } = pageOne()
  const comment = { dataset: { commentId: "30" } }
  list.children.push(comment)
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.element = section
  const resolvers = []
  unreadReply = () => new Promise((resolve) => { resolvers.push(resolve) })
  try {
    controller.connect()
    const oldObserver = mentionObservers.at(-1)
    controller.disconnect()
    controller.connect()
    const newObserver = mentionObservers.at(-1)
    assert.equal(resolvers.length, 2)

    resolvers[0]({ ok: true, redirected: false, json: async () => [30] })
    await new Promise((resolve) => setImmediate(resolve))
    assert.equal(oldObserver.observed.size, 0)
    assert.equal(newObserver.observed.size, 0)
    assert.equal(controller.observedMentions.has(comment), true)

    resolvers[1]({ ok: true, redirected: false, json: async () => [30] })
    await new Promise((resolve) => setImmediate(resolve))
    assert.equal(newObserver.observed.has(comment), true)
  } finally {
    controller.disconnect()
    unreadReply = null
  }
})

test("an unread candidate body from an earlier connection cannot observe the reconnected page", async () => {
  const { section, list } = pageOne()
  const comment = { dataset: { commentId: "32" } }
  list.children.push(comment)
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.element = section
  let resolveBody
  unreadReply = async () => ({ ok: true, redirected: false,
    json: () => new Promise((resolve) => { resolveBody = resolve }) })
  try {
    controller.connect()
    await new Promise((resolve) => setImmediate(resolve))
    controller.disconnect()
    unreadReply = async () => ({ ok: true, redirected: false, json: async () => [] })
    controller.connect()
    await new Promise((resolve) => setImmediate(resolve))
    const newObserver = mentionObservers.at(-1)

    resolveBody([32])
    await new Promise((resolve) => setImmediate(resolve))
    assert.equal(newObserver.observed.size, 0)
    assert.equal(controller.observedMentions.has(comment), true)
  } finally {
    controller.disconnect()
    unreadReply = null
  }
})

test("an unread candidate failure from an earlier connection cannot retry or clear new candidates", async () => {
  const { section, list } = pageOne()
  const comment = { dataset: { commentId: "31" } }
  list.children.push(comment)
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.element = section
  const resolvers = []
  let attempts = 0
  unreadReply = () => {
    attempts++
    return new Promise((resolve) => { resolvers.push(resolve) })
  }
  const originalError = console.error
  console.error = () => {}
  try {
    controller.connect()
    controller.disconnect()
    controller.connect()
    assert.equal(attempts, 2)
    resolvers[0]({ ok: false, redirected: false })
    await new Promise((resolve) => setTimeout(resolve, 90))
    assert.equal(attempts, 2, "old failure must not retry")
    assert.equal(controller.unreadRetries.size, 0)
    assert.equal(controller.observedMentions.has(comment), true, "old failure must not clear new candidates")

    resolvers[1]({ ok: true, redirected: false, json: async () => [31] })
    await new Promise((resolve) => setImmediate(resolve))
    assert.equal(mentionObservers.at(-1).observed.has(comment), true)
  } finally {
    controller.disconnect()
    unreadReply = null
    console.error = originalError
  }
})

test("a failed unread candidate request retries without a feed sync and stops on disconnect", async () => {
  requested = []
  unreadIds = [30]
  let attempts = 0
  unreadReply = async () => ++attempts === 1
    ? { ok: false, redirected: false }
    : { ok: true, redirected: false, json: async () => unreadIds }
  const originalError = console.error
  console.error = () => {}
  const { section, list } = pageOne()
  const comment = { dataset: { commentId: "30" } }
  list.children.push(comment)
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.element = section
  try {
    controller.connect()
    await new Promise((resolve) => setTimeout(resolve, 90))
    assert.equal(attempts, 2)
    assert.equal(mentionObservers.at(-1).observed.has(comment), true)
  } finally {
    controller.disconnect()
    unreadReply = null
    console.error = originalError
  }

  requested = []
  attempts = 0
  unreadReply = async () => { attempts++; return { ok: false, redirected: false } }
  console.error = () => {}
  const disconnected = new ThreadsOrder()
  disconnected.pageValue = 1
  disconnected.element = section
  try {
    disconnected.connect()
    await new Promise((resolve) => setImmediate(resolve))
    disconnected.disconnect()
    await new Promise((resolve) => setTimeout(resolve, 90))
    assert.equal(attempts, 1)
  } finally {
    disconnected.disconnect()
    unreadReply = null
    console.error = originalError
  }

  attempts = 0
  unreadReply = async () => { attempts++; return { ok: false, redirected: false } }
  console.error = () => {}
  const exhausted = new ThreadsOrder()
  exhausted.pageValue = 1
  exhausted.element = section
  try {
    exhausted.connect()
    await new Promise((resolve) => setTimeout(resolve, 180))
    assert.equal(attempts, 3, "candidate discovery is bounded to two retries")
  } finally {
    exhausted.disconnect()
    unreadReply = null
    console.error = originalError
  }
})

test("a visible comment sends only one read request while a previous request is pending", async () => {
  patchRequests = []
  unreadIds = [20]
  const { section, list } = pageOne()
  const comment = { dataset: { commentId: "20" } }
  list.children.push(comment)
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.unreadUrlValue = "/comment_mentions/unread"
  controller.element = section
  controller.connect()
  await new Promise((resolve) => setImmediate(resolve))
  let resolveFetch
  fetchReply = () => new Promise((resolve) => { resolveFetch = resolve })
  try {
    const observer = mentionObservers.at(-1)
    const pending = observer.intersect(comment, true)
    await observer.intersect(comment, true)
    assert.equal(patchRequests.length, 1)
    resolveFetch({ ok: true, redirected: false })
    await pending
    await new Promise((resolve) => setImmediate(resolve))
    assert.equal(observer.observed.has(comment), false)
  } finally {
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
    controller.disconnect()
  }
})

test("a stale intersection does not mark a comment that left view during another request", async () => {
  patchRequests = []
  unreadIds = [20, 21]
  const { section, list } = pageOne()
  const first = { dataset: { commentId: "20" } }
  const second = { dataset: { commentId: "21" } }
  list.children.push(first, second)
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.element = section
  controller.connect()
  await new Promise((resolve) => setImmediate(resolve))
  let resolveFetch
  fetchReply = () => new Promise((resolve) => { resolveFetch = resolve })
  try {
    const observer = mentionObservers.at(-1)
    const pending = observer.callback([{ target: first, isIntersecting: true }, { target: second, isIntersecting: true }])
    observer.intersect(second, false)
    await new Promise((resolve) => setImmediate(resolve))
    assert.deepEqual(patchRequests.map((request) => request.url), ["/comment_mentions/20/read"])
    fetchReply = async () => ({ ok: true, redirected: false })
    resolveFetch({ ok: true, redirected: false })
    await pending
    await new Promise((resolve) => setImmediate(resolve))
  } finally {
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
    controller.disconnect()
  }
})

test("a failed read retries once while visible and stops after success", async () => {
  patchRequests = []
  unreadIds = [22]
  const { section, list } = pageOne()
  const comment = { dataset: { commentId: "22" } }
  list.children.push(comment)
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.element = section
  controller.connect()
  await new Promise((resolve) => setImmediate(resolve))
  const originalError = console.error
  let attempts = 0
  console.error = () => {}
  fetchReply = async () => (++attempts === 1
    ? { ok: false, redirected: false }
    : { ok: true, redirected: false })
  try {
    const observer = mentionObservers.at(-1)
    await observer.intersect(comment, true)
    await new Promise((resolve) => setTimeout(resolve, 150))
    assert.deepEqual(patchRequests.map((request) => request.url),
      ["/comment_mentions/22/read", "/comment_mentions/22/read"])
    assert.equal(observer.observed.has(comment), false)
  } finally {
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
    console.error = originalError
    controller.disconnect()
  }
})

test("failed reads stop after two retries and cancel when a comment leaves view", async () => {
  patchRequests = []
  unreadIds = [23]
  const { section, list } = pageOne()
  const comment = { dataset: { commentId: "23" } }
  list.children.push(comment)
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.element = section
  controller.connect()
  await new Promise((resolve) => setImmediate(resolve))
  const originalError = console.error
  console.error = () => {}
  fetchReply = async () => ({ ok: false, redirected: false })
  try {
    const observer = mentionObservers.at(-1)
    await observer.intersect(comment, true)
    await new Promise((resolve) => setTimeout(resolve, 180))
    assert.equal(patchRequests.length, 3)
    await new Promise((resolve) => setTimeout(resolve, 80))
    assert.equal(patchRequests.length, 3)
    await observer.intersect(comment, false)
    await observer.intersect(comment, true)
    await new Promise((resolve) => setImmediate(resolve))
    assert.equal(patchRequests.length, 4)
    await observer.intersect(comment, false)
    await new Promise((resolve) => setTimeout(resolve, 80))
    assert.equal(patchRequests.length, 4)
  } finally {
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
    console.error = originalError
    controller.disconnect()
  }
})

test("nonrecipients and recipients revisiting read or dismissed mentions send no PATCH", async () => {
  patchRequests = []
  unreadIds = []
  const { section, list } = pageOne()
  list.children.push({ dataset: { commentId: "20" } })
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.unreadUrlValue = "/comment_mentions/unread"
  controller.element = section
  controller.connect()
  await new Promise((resolve) => setImmediate(resolve))
  assert.equal(mentionObservers.at(-1).observed.size, 0)
  assert.equal(patchRequests.length, 0)
  controller.disconnect()

  const revisit = new ThreadsOrder()
  revisit.pageValue = 1
  revisit.unreadUrlValue = "/comment_mentions/unread"
  revisit.element = section
  revisit.connect()
  await new Promise((resolve) => setImmediate(resolve))
  assert.equal(mentionObservers.at(-1).observed.size, 0)
  assert.equal(patchRequests.length, 0)
  revisit.disconnect()
})

test("direct comment links wait for the hash-scrolled comment to intersect", async () => {
  patchRequests = []
  unreadIds = [42]
  const { section, messages, list } = pageOne()
  messages.getBoundingClientRect = () => ({ top: 0, bottom: 100 })
  const comment = { id: "comment_42", dataset: { commentId: "42" },
    getBoundingClientRect: () => ({ top: 200, bottom: 240 }),
    scrollIntoView() { this.scrolled = true } }
  list.children.push(comment)
  anchoredComment = comment
  messages.contains = (item) => item === comment
  try {
    controllerWindow.location.hash = "#comment_42"
    const controller = new ThreadsOrder()
    controller.pageValue = 2
    controller.unreadUrlValue = "/comment_mentions/unread"
    controller.element = section
    controller.connect()
    await new Promise((resolve) => setImmediate(resolve))
    assert.equal(comment.scrolled, true)
    assert.equal(patchRequests.length, 0)
    await mentionObservers.at(-1).intersect(comment, true)
    assert.equal(patchRequests[0].url, "/comment_mentions/42/read")
    controller.disconnect()
  } finally {
    controllerWindow.location.hash = ""
    anchoredComment = null
  }
})

test("Turbo caches page one hidden with reader scroll and follow preference, then restores both", () => {
  const { section, messages } = pageOne(100)
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.element = section
  controller.connect()
  messages.scrollTop = 100
  controller.onFeedScroll()
  assert.equal(controller.followLatest, false)

  listeners.get("turbo:before-cache")()
  assert.equal(messages["data-initial-scroll-pending"], "")
  assert.equal(section.dataset.threadsFollowLatest, "false")
  assert.equal(section.dataset.threadsScrollTop, "100")
  controller.disconnect()
  messages.scrollTop = 0

  const restored = new ThreadsOrder()
  restored.pageValue = 1
  restored.element = section
  restored.connect()
  assert.equal(restored.followLatest, false)
  assert.equal(messages.scrollTop, 100)
  assert.equal(messages["data-initial-scroll-pending"], undefined)
  assert.equal(section.dataset.threadsFollowLatest, undefined)
  restored.disconnect()
})

test("Turbo restores a desktop reader's position and follow preference", () => {
  const { section, messages } = pageOne(120)
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.element = section
  controller.connect()
  controller.media.matches = true
  controller.sync()
  messages.scrollTop = 120
  controller.onFeedScroll()
  listeners.get("turbo:before-cache")()
  controller.disconnect()
  messages.scrollTop = 0

  const restored = new ThreadsOrder()
  restored.pageValue = 1
  restored.element = section
  restored.connect()
  restored.media.matches = true
  restored.sync()
  assert.equal(restored.followLatest, false)
  assert.equal(messages.scrollTop, 120)
  restored.disconnect()
})

test("older pages are not hidden or saved before Turbo caches", () => {
  const { section, messages } = pageOne(40)
  const controller = new ThreadsOrder()
  controller.pageValue = 2
  controller.element = section
  controller.connect()
  listeners.get("turbo:before-cache")()
  assert.equal(messages["data-initial-scroll-pending"], undefined)
  assert.equal(section.dataset.threadsFollowLatest, undefined)
  controller.disconnect()
})

test("restoring a clamped scroll position does not re-enable live follow", () => {
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.followLatest = false
  controller.media = { matches: false }
  controller.feed = feed(20)

  controller.syncScroll(controller.feed, 300)
  assert.equal(controller.feed.scrollTop, 20)
  controller.onFeedScroll()
  assert.equal(controller.followLatest, false)

  controller.feed.scrollTop = 0
  controller.onFeedScroll()
  assert.equal(controller.followLatest, true)
})

test("a real scroll after a silent restoration is not ignored", () => {
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.followLatest = false
  controller.media = { matches: false }
  controller.feed = feed(200)

  controller.syncScroll(controller.feed, 150)
  controller.feed.scrollTop = 190
  controller.onFeedScroll()
  assert.equal(controller.followLatest, true)
})

test("page one still follows new content while the reader is near the bottom", () => {
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.followLatest = true
  controller.media = { matches: false }
  controller.feed = feed(200)

  controller.syncScroll(controller.feed, 0)
  assert.equal(controller.feed.scrollTop, 200)
  controller.feed.scrollHeight = 330
  controller.syncScroll(controller.feed, controller.feed.scrollTop)
  assert.equal(controller.feed.scrollTop, 230)
  controller.feed.scrollTop = 0
  controller.onFeedScroll()
  assert.equal(controller.followLatest, false)
})

test("desktop opens at latest and follows only near the bottom of the internal feed", () => {
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.followLatest = true
  controller.media = { matches: true }
  controller.feed = feed(300)
  controller.syncScroll(controller.feed, 0)
  assert.equal(controller.feed.scrollTop, 300)
  controller.feed.scrollHeight += 50
  controller.syncScroll(controller.feed, controller.feed.scrollTop)
  assert.equal(controller.feed.scrollTop, 350)

  controller.feed.scrollTop = 100
  controller.onFeedScroll()
  assert.equal(controller.followLatest, false)
  controller.feed.scrollHeight += 50
  controller.syncScroll(controller.feed, controller.feed.scrollTop)
  assert.equal(controller.feed.scrollTop, 100)
  controller.feed.scrollTop = 390
  controller.onFeedScroll()
  assert.equal(controller.followLatest, true)
})

test("older pages and page-scroll fallback do not auto-scroll", () => {
  const controller = new ThreadsOrder()
  controller.pageValue = 2
  controller.followLatest = false
  controller.media = { matches: false }
  controller.feed = feed(200)
  controller.syncScroll(controller.feed, 100)
  controller.feed.scrollTop = 190
  controller.onFeedScroll()
  assert.equal(controller.followLatest, false)

  controller.feed = feed(200, "visible")
  controller.followLatest = true
  controller.syncScroll(controller.feed, 100)
  assert.equal(controller.feed.scrollTop, 0)
})

function olderReader() {
  const older = {
    href: "https://example.test/threads?page=2#comments",
    dataset: { action: "threads-order#loadOlder" },
    remove() { this.parentElement.children.pop(); this.parentElement = null }
  }
  const nav = { children: [older], remove() { this.removed = true } }
  older.parentElement = nav
  const list = {
    dataset: {},
    querySelectorAll: () => list.children.filter((item) => item.dataset.commentId),
    children: [{ id: "comment_26", dataset: { commentId: "26" }, leadingSeparator: true }],
    get firstElementChild() { return this.children[0] },
    prepend(...items) { this.children.unshift(...items) },
    append(...items) {
      this.children = this.children.filter((item) => !items.includes(item)).concat(items)
    }
  }
  let controller
  const height = (item) => controller.media.matches ? item.desktopHeight ?? 50 : item.mobileHeight ?? 50
  const position = (item) => list.children.slice(0, list.children.indexOf(item))
    .reduce((sum, previous) => sum + height(previous), 0)
  const rect = (item) => {
    const top = position(item) - messages.scrollTop
    return { top, bottom: top + height(item) }
  }
  const itemRect = { getBoundingClientRect() { return rect(this) } }
  Object.setPrototypeOf(list.children[0], itemRect)
  const prepend = list.prepend.bind(list)
  list.prepend = (...items) => {
    items.forEach((item) => Object.setPrototypeOf(item, itemRect))
    prepend(...items)
  }
  const append = list.append.bind(list)
  list.append = (...items) => {
    items.forEach((item) => Object.setPrototypeOf(item, itemRect))
    append(...items)
  }
  const messages = {
    overflowY: "auto", clientHeight: 100, scrollTop: 0,
    removeAttribute() {},
    getBoundingClientRect() { return { top: 0, bottom: 100 } },
    get scrollHeight() { return 100 + list.children.reduce((sum, item) => sum + height(item), 0) },
    querySelector: (selector) => selector === ".threads-list" ? list :
      selector === ".threads-pages a[data-action]" && !nav.removed ? older : null
  }
  controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.followLatest = true
  controller.media = { matches: false }
  controller.feed = messages
  controller.list = list
  return { controller, messages, list, older, nav }
}

function olderFragment(ids, nextPage) {
  const entries = { children: ids.map((id) => ({ id: `comment_${id}`, dataset: { commentId: String(id) }, leadingSeparator: true })) }
  const older = nextPage ? { href: `https://example.test/threads?page=${nextPage}#comments` } : null
  return { querySelector: (selector) => selector === ".threads-list" ? entries : older }
}

test("loading older comments prepends, maintains visual position, and continues until exhausted", async () => {
  requested = []
  fragments = [olderFragment([24, 25], 3), olderFragment([22, 23], null)]
  const { controller, messages, list, older, nav } = olderReader()
  controller.onFeedScroll()
  await new Promise((resolve) => setImmediate(resolve))
  assert.deepEqual(list.children.map((item) => item.id), ["comment_24", "comment_25", "comment_26"])
  assert.deepEqual(list.children.map((item, index) => item.leadingSeparator && index > 0), [false, true, true])
  assert.equal(messages.scrollTop, 100)
  assert.equal(controller.followLatest, false)
  assert.equal(older.href, "https://example.test/threads?page=3#comments")
  assert.equal(new URL(requested[0]).searchParams.get("older_before"), "26")

  messages.scrollTop = 0
  controller.onFeedScroll()
  await new Promise((resolve) => setImmediate(resolve))
  assert.deepEqual(list.children.map((item) => item.id), ["comment_22", "comment_23", "comment_24", "comment_25", "comment_26"])
  assert.equal(messages.scrollTop, 100)
  assert.equal(new URL(requested[1]).searchParams.get("older_before"), "24")
  assert.equal(nav.removed, true)
  controller.onFeedScroll()
  assert.equal(requested.length, 2)
})

test("desktop top scrolling loads older game comments using the oldest visible cursor", async () => {
  requested = []
  fragments = [olderFragment([24, 25], null)]
  const { controller, list, messages, older } = olderReader()
  controller.media.matches = true
  older.href = "https://example.test/games/42?page=2#comments"
  controller.onFeedScroll()
  await new Promise((resolve) => setImmediate(resolve))

  assert.equal(new URL(requested[0]).pathname, "/games/42")
  assert.equal(new URL(requested[0]).searchParams.get("older_before"), "26")
  assert.deepEqual(list.children.map((item) => item.id), ["comment_24", "comment_25", "comment_26"])
  assert.equal(messages.scrollTop, 100)
  assert.equal(controller.followLatest, false)
})

test("game comments reuse cursor loading without leaving their game's pagination route", async () => {
  requested = []
  fragments = [olderFragment([24, 25], 3), olderFragment([22, 23], null)]
  const { controller, older, list, messages } = olderReader()
  older.href = "https://example.test/games/42?page=2#comments"
  fragments[0].querySelector(".threads-pages a[data-action]").href =
    "https://example.test/games/42?page=3#comments"

  await controller.loadOlder()

  assert.equal(new URL(requested[0]).pathname, "/games/42")
  assert.equal(new URL(requested[0]).searchParams.get("older_before"), "26")
  assert.equal(older.href, "https://example.test/games/42?page=3#comments")
  assert.deepEqual(list.children.map((item) => item.id), ["comment_24", "comment_25", "comment_26"])

  await controller.loadOlder()
  assert.equal(new URL(requested[1]).pathname, "/games/42")
  assert.equal(new URL(requested[1]).searchParams.get("older_before"), "24")
  assert.deepEqual(list.children.map((item) => item.id),
    ["comment_22", "comment_23", "comment_24", "comment_25", "comment_26"])

  controller.media.matches = true
  controller.element = { querySelector: (selector) => selector === ".threads-feed" ? messages : {} }
  controller.resizeObserver = { unobserve() {}, observe() {} }
  controller.sync()
  assert.deepEqual(list.children.map((item) => item.id),
    ["comment_22", "comment_23", "comment_24", "comment_25", "comment_26"])
})

test("manual Older link uses progressive loading only when the feed scrolls", async () => {
  fragments = [olderFragment([25], null)]
  const { controller, messages } = olderReader()
  let prevented = false
  await controller.loadOlder({ preventDefault() { prevented = true } })
  assert.equal(prevented, true)
  assert.equal(messages.scrollTop, 50)

  const fallback = olderReader()
  fallback.messages.overflowY = "visible"
  prevented = false
  await fallback.controller.loadOlder({ preventDefault() { prevented = true } })
  assert.equal(prevented, false)
})

function replaceFeed(controller, messages, ids) {
  const replacementList = {
    dataset: {}, children: ids.map((id) => ({ id: `comment_${id}`, dataset: { commentId: String(id) }, leadingSeparator: true })),
    querySelectorAll: () => replacementList.children.filter((item) => item.dataset.commentId),
    prepend(...items) { this.children.unshift(...items) },
    append(...items) {
      this.children = this.children.filter((item) => !items.includes(item)).concat(items)
    }
  }
  const nav = { children: [], remove() { this.removed = true } }
  const newerLink = {
    href: "https://example.test/threads?page=2#comments",
    parentElement: nav,
    remove() { nav.children.pop(); this.parentElement = null }
  }
  nav.children.push(newerLink)
  const replacement = feed(300)
  replacement.getBoundingClientRect = () => ({ top: 0, bottom: 100 })
  const itemRect = {
    getBoundingClientRect() {
      const top = replacementList.children.indexOf(this) * 50 - replacement.scrollTop
      return { top, bottom: top + 50 }
    }
  }
  replacementList.children.forEach((item) => Object.setPrototypeOf(item, itemRect))
  const prepend = replacementList.prepend.bind(replacementList)
  replacementList.prepend = (...items) => {
    items.forEach((item) => Object.setPrototypeOf(item, itemRect))
    prepend(...items)
  }
  const append = replacementList.append.bind(replacementList)
  replacementList.append = (...items) => {
    items.forEach((item) => Object.setPrototypeOf(item, itemRect))
    append(...items)
  }
  replacement.dataset = {}
  replacement.removeAttribute = () => {}
  replacement.addEventListener = () => {}
  replacement.removeEventListener = () => {}
  replacement.querySelector = (selector) => ({
    ".threads-list": replacementList, ".threads-pages": null,
    ".threads-pages a[data-action]": nav.removed ? null : newerLink
  })[selector]
  controller.element = { querySelector: (selector) => selector === ".threads-feed" ? replacement : {} }
  controller.resizeObserver = { disconnect() {}, observe() {} }
  controller.onFeedScroll = controller.onFeedScroll.bind(controller)
  messages.removeEventListener = () => {}
  return { replacementList, newerLink, nav, replacement }
}

test("shared Turbo feed replacement discovers a recipient's new unread comment without recipient metadata", async () => {
  patchRequests = []
  unreadIds = []
  const { section, messages } = pageOne()
  const controller = new ThreadsOrder()
  controller.pageValue = 1
  controller.element = section
  controller.connect()
  const observer = mentionObservers.at(-1)

  unreadIds = [27]
  const { replacementList } = replaceFeed(controller, messages, [27, 28])
  controller.sync()
  await new Promise((resolve) => setImmediate(resolve))
  assert.equal(observer.observed.has(replacementList.children[0]), true)
  assert.equal(observer.observed.has(replacementList.children[1]), false)
  await observer.intersect(replacementList.children[0], true)
  assert.equal(patchRequests.length, 1)
  assert.equal(patchRequests[0].url, "/comment_mentions/27/read")
  controller.disconnect()
})

test("live feed replacement retains loaded history and its next Older link", () => {
  const { controller, messages, list } = olderReader()
  list.prepend({ id: "comment_25", dataset: { commentId: "25" }, leadingSeparator: true })
  const { replacementList, newerLink, replacement } = replaceFeed(controller, messages, [27])
  controller.historyLoaded = true
  controller.followLatest = false
  controller.nextOlderPage = 3
  messages.scrollTop = 40

  controller.sync()

  assert.deepEqual(replacementList.children.map((item) => item.id), ["comment_25", "comment_26", "comment_27"])
  assert.deepEqual(replacementList.children.map((item, index) => item.leadingSeparator && index > 0), [false, true, true])
  assert.equal(newerLink.href, "https://example.test/threads?page=3#comments")
  assert.equal(replacement.scrollTop, 40)
})

test("desktop live feed replacement retains chronological loaded history and reader position", () => {
  const { controller, messages, list } = olderReader()
  controller.media.matches = true
  list.prepend({ id: "comment_25", dataset: { commentId: "25" } })
  const { replacementList, replacement } = replaceFeed(controller, messages, [27])
  controller.historyLoaded = true
  controller.followLatest = false
  controller.nextOlderPage = 3
  messages.scrollTop = 40
  controller.sync()

  assert.deepEqual(replacementList.children.map((item) => item.id), ["comment_25", "comment_26", "comment_27"])
  assert.equal(replacement.scrollTop, 40)
})

test("a live replacement during a pending fetch merges prior history, current comments and the batch", async () => {
  requested = []
  fragments = [olderFragment([23, 24], 4)]
  let resolveFetch
  fetchReply = () => new Promise((resolve) => { resolveFetch = resolve })
  try {
    const { controller, messages, list, older } = olderReader()
    list.prepend({ id: "comment_25", dataset: { commentId: "25" } })
    const pending = controller.loadOlder()
    const { replacementList, newerLink } = replaceFeed(controller, messages, [26, 27])
    controller.sync()
    resolveFetch({ ok: true, redirected: false, text: async () => "fragment" })
    await pending

    assert.deepEqual(replacementList.children.map((item) => item.id),
      ["comment_23", "comment_24", "comment_25", "comment_26", "comment_27"])
    assert.equal(newerLink.href, "https://example.test/threads?page=4#comments")
    assert.equal(older.href, "https://example.test/threads?page=2#comments")
    assert.equal(new URL(requested[0]).searchParams.get("older_before"), "25")
  } finally {
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
  }
})

test("a mobile fetch finishing on desktop prepends the older batch chronologically", async () => {
  requested = []
  fragments = [olderFragment([22, 23], 4)]
  let resolveFetch
  fetchReply = () => new Promise((resolve) => { resolveFetch = resolve })
  try {
    const { controller, list, messages } = olderReader()
    list.prepend(
      { id: "comment_24", dataset: { commentId: "24" } },
      { id: "comment_25", dataset: { commentId: "25" } }
    )
    const pending = controller.loadOlder()
    controller.media.matches = true
    controller.element = { querySelector: (selector) => selector === ".threads-feed" ? messages : {} }
    controller.resizeObserver = { unobserve() {}, observe() {} }
    controller.sync()
    controller.onFeedScroll()
    assert.equal(requested.length, 1, "desktop scroll must not start another fetch")

    resolveFetch({ ok: true, redirected: false, text: async () => "fragment" })
    await pending

    assert.deepEqual(list.children.map((item) => item.id),
      ["comment_22", "comment_23", "comment_24", "comment_25", "comment_26"])
    assert.equal(controller.nextOlderPage, 4)
    assert.equal(new URL(requested[0]).searchParams.get("older_before"), "24")
  } finally {
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
  }
})

test("a desktop fetch preserves the visible mobile comment despite different wrapping heights", async () => {
  fragments = [olderFragment([22, 23], 4)]
  fragments[0].querySelector(".threads-list").children.forEach((item) => {
    item.mobileHeight = 70
    item.desktopHeight = 20
  })
  let resolveFetch
  fetchReply = () => new Promise((resolve) => { resolveFetch = resolve })
  try {
    const { controller, list, messages } = olderReader()
    list.prepend(
      { id: "comment_24", dataset: { commentId: "24" }, mobileHeight: 70, desktopHeight: 20 },
      { id: "comment_25", dataset: { commentId: "25" }, mobileHeight: 70, desktopHeight: 20 }
    )
    list.children[2].mobileHeight = 70
    list.children[2].desktopHeight = 20
    messages.scrollTop = 40
    controller.onFeedScroll()
    assert.equal(controller.followLatest, false)
    const pending = controller.loadOlder()
    controller.media.matches = true
    controller.element = { querySelector: (selector) => selector === ".threads-feed" ? messages : {} }
    controller.resizeObserver = { unobserve() {}, observe() {} }
    controller.sync()

    resolveFetch({ ok: true, redirected: false, text: async () => "fragment" })
    await pending
    assert.deepEqual(list.children.map((item) => item.id),
      ["comment_22", "comment_23", "comment_24", "comment_25", "comment_26"])

    controller.media.matches = false
    controller.sync()
    assert.equal(messages.scrollTop, 180)
    assert.equal(list.children[2].getBoundingClientRect().top, -40)
    assert.equal(controller.followLatest, false)

    messages.clientHeight = messages.scrollHeight - messages.scrollTop - 10
    controller.onFeedScroll() // Scroll event from the restoration.
    assert.equal(controller.followLatest, false)
    messages.scrollTop += 5
    controller.onFeedScroll() // A real user scroll must not be suppressed.
    assert.equal(controller.followLatest, true)
  } finally {
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
  }
})

test("a desktop media callback retains chronological order and the visible anchor", () => {
  const { controller, list, messages } = olderReader()
  list.prepend(
    { id: "comment_24", dataset: { commentId: "24" }, mobileHeight: 70, desktopHeight: 20 },
    { id: "comment_25", dataset: { commentId: "25" }, mobileHeight: 70, desktopHeight: 20 }
  )
  list.children[2].mobileHeight = 70
  list.children[2].desktopHeight = 20
  controller.followLatest = false
  messages.scrollTop = 90
  controller.onFeedScroll()
  controller.element = { querySelector: (selector) => selector === ".threads-feed" ? messages : {} }
  controller.resizeObserver = { unobserve() {}, observe() {} }

  controller.media.matches = true // CSS has already changed dimensions before the change callback.
  controller.sync()
  assert.deepEqual(list.children.map((item) => item.id), ["comment_24", "comment_25", "comment_26"])

  controller.media.matches = false
  controller.sync()
  assert.equal(messages.scrollTop, 90)
  assert.equal(list.children[1].getBoundingClientRect().top, -20)
  assert.equal(controller.followLatest, false)
})

test("returning to mobile before an older fetch resolves preserves its anchor for the inserted batch", async () => {
  fragments = [olderFragment([22, 23], 4)]
  fragments[0].querySelector(".threads-list").children.forEach((item) => {
    item.mobileHeight = 70
    item.desktopHeight = 20
  })
  let resolveFetch
  fetchReply = () => new Promise((resolve) => { resolveFetch = resolve })
  try {
    const { controller, list, messages } = olderReader()
    list.prepend(
      { id: "comment_24", dataset: { commentId: "24" }, mobileHeight: 70, desktopHeight: 20 },
      { id: "comment_25", dataset: { commentId: "25" }, mobileHeight: 70, desktopHeight: 20 }
    )
    list.children[2].mobileHeight = 70
    list.children[2].desktopHeight = 20
    messages.scrollTop = 40
    controller.onFeedScroll()
    const pending = controller.loadOlder()
    controller.media.matches = true
    controller.element = { querySelector: (selector) => selector === ".threads-feed" ? messages : {} }
    controller.resizeObserver = { unobserve() {}, observe() {} }
    controller.sync()
    assert.equal(controller.mobileAnchor.id, "comment_24")

    controller.media.matches = false
    controller.sync()
    assert.equal(messages.scrollTop, 40)
    assert.equal(controller.mobileAnchor.id, "comment_24")

    controller.media.matches = true
    controller.sync()
    assert.equal(controller.mobileAnchor.id, "comment_24")
    controller.media.matches = false
    controller.sync()

    resolveFetch({ ok: true, redirected: false, text: async () => "fragment" })
    await pending
    assert.deepEqual(list.children.map((item) => item.id),
      ["comment_22", "comment_23", "comment_24", "comment_25", "comment_26"])
    assert.equal(messages.scrollTop, 180)
    assert.equal(list.children[2].getBoundingClientRect().top, -40)
    assert.equal(controller.mobileAnchor, null)
    assert.equal(controller.followLatest, false)
  } finally {
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
  }
})

test("scrolling during an older fetch restores the reader's latest visible comment", async () => {
  fragments = [olderFragment([22, 23], 4)]
  let resolveFetch
  fetchReply = () => new Promise((resolve) => { resolveFetch = resolve })
  try {
    const { controller, list, messages } = olderReader()
    list.prepend(
      { id: "comment_24", dataset: { commentId: "24" } },
      { id: "comment_25", dataset: { commentId: "25" } }
    )
    messages.scrollTop = 40
    controller.onFeedScroll()
    const pending = controller.loadOlder()
    assert.equal(controller.mobileAnchor.id, "comment_24")

    controller.syncScroll(messages, 50)
    controller.onFeedScroll() // Ignore the scroll event caused by restoration.
    assert.equal(controller.mobileAnchor.offset, -40)

    messages.scrollTop = 55
    controller.onFeedScroll()
    assert.equal(controller.mobileAnchor.id, "comment_25")
    assert.equal(controller.mobileAnchor.offset, -5)
    assert.equal(controller.followLatest, false)

    resolveFetch({ ok: true, redirected: false, text: async () => "fragment" })
    await pending
    assert.deepEqual(list.children.map((item) => item.id),
      ["comment_22", "comment_23", "comment_24", "comment_25", "comment_26"])
    assert.equal(messages.scrollTop, 155)
    assert.equal(list.children[3].id, "comment_25")
    assert.equal(list.children[3].getBoundingClientRect().top, -5)
    assert.equal(controller.followLatest, false)
  } finally {
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
  }
})

test("scrolling into the follow zone during an older fetch preserves the newest visible comment", async () => {
  fragments = [olderFragment([22, 23], 4)]
  let resolveFetch
  fetchReply = () => new Promise((resolve) => { resolveFetch = resolve })
  try {
    const { controller, list, messages } = olderReader()
    list.prepend(
      { id: "comment_24", dataset: { commentId: "24" } },
      { id: "comment_25", dataset: { commentId: "25" } }
    )
    messages.scrollTop = 40
    controller.onFeedScroll()
    const pending = controller.loadOlder()
    assert.equal(controller.mobileAnchor.id, "comment_24")

    messages.scrollTop = 145
    controller.onFeedScroll()
    assert.equal(controller.followLatest, true)
    assert.equal(controller.mobileAnchor.id, "comment_26")
    assert.equal(controller.mobileAnchor.offset, -45)

    resolveFetch({ ok: true, redirected: false, text: async () => "fragment" })
    await pending
    assert.equal(messages.scrollTop, 245)
    assert.equal(list.children[4].getBoundingClientRect().top, -45)
    assert.equal(controller.followLatest, false)
    controller.onFeedScroll() // Restoring the anchor must not re-enable follow.
    assert.equal(controller.followLatest, false)
    messages.scrollTop = 250
    controller.onFeedScroll()
    assert.equal(controller.followLatest, true)
  } finally {
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
  }
})

test("a mobile load started while following latest restores the adjusted position after desktop response", async () => {
  fragments = [olderFragment([22, 23], 4)]
  let resolveFetch
  fetchReply = () => new Promise((resolve) => { resolveFetch = resolve })
  try {
    const { controller, list, messages } = olderReader()
    list.prepend(
      { id: "comment_24", dataset: { commentId: "24" } },
      { id: "comment_25", dataset: { commentId: "25" } }
    )
    assert.equal(controller.followLatest, true)
    const pending = controller.loadOlder()
    controller.media.matches = true
    controller.element = { querySelector: (selector) => selector === ".threads-feed" ? messages : {} }
    controller.resizeObserver = { unobserve() {}, observe() {} }
    controller.sync()

    resolveFetch({ ok: true, redirected: false, text: async () => "fragment" })
    await pending
    controller.media.matches = false
    controller.sync()

    assert.equal(controller.followLatest, false)
    assert.equal(messages.scrollTop, 100)
  } finally {
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
  }
})

test("returning to mobile without the saved comment retains the feed scroll position", () => {
  const { controller, messages } = olderReader()
  messages.scrollTop = 35
  controller.followLatest = false
  controller.media.matches = true
  controller.element = { querySelector: (selector) => selector === ".threads-feed" ? messages : {} }
  controller.resizeObserver = { unobserve() {}, observe() {} }
  controller.sync()
  controller.list.children.length = 0
  messages.scrollTop = 35

  controller.media.matches = false
  controller.sync()
  assert.equal(messages.scrollTop, 35)
  assert.equal(controller.followLatest, false)
})

test("a desktop live replacement during a mobile fetch retains chronological history", async () => {
  fragments = [olderFragment([22, 23], 4)]
  let resolveFetch
  fetchReply = () => new Promise((resolve) => { resolveFetch = resolve })
  try {
    const { controller, messages, list } = olderReader()
    list.prepend(
      { id: "comment_24", dataset: { commentId: "24" } },
      { id: "comment_25", dataset: { commentId: "25" } }
    )
    const pending = controller.loadOlder()
    controller.media.matches = true
    controller.element = { querySelector: (selector) => selector === ".threads-feed" ? messages : {} }
    controller.resizeObserver = { unobserve() {}, observe() {}, disconnect() {} }
    controller.sync()
    const { replacementList, newerLink } = replaceFeed(controller, messages, [26, 27])
    controller.sync()

    resolveFetch({ ok: true, redirected: false, text: async () => "fragment" })
    await pending

    assert.deepEqual(replacementList.children.map((item) => item.id),
      ["comment_22", "comment_23", "comment_24", "comment_25", "comment_26", "comment_27"])
    assert.equal(newerLink.href, "https://example.test/threads?page=4#comments")
  } finally {
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
  }
})

test("an exhausted in-flight fetch removes the replacement link, not the detached link", async () => {
  fragments = [olderFragment([25], null)]
  let resolveFetch
  fetchReply = () => new Promise((resolve) => { resolveFetch = resolve })
  try {
    const { controller, messages, older, nav } = olderReader()
    const pending = controller.loadOlder()
    const { replacementList, newerLink, nav: currentNav } = replaceFeed(controller, messages, [27])
    controller.sync()
    resolveFetch({ ok: true, redirected: false, text: async () => "fragment" })
    await pending

    assert.deepEqual(replacementList.children.map((item) => item.id), ["comment_25", "comment_26", "comment_27"])
    assert.equal(currentNav.removed, true)
    assert.equal(newerLink.parentElement, null)
    assert.equal(nav.removed, undefined)
    assert.equal(older.parentElement, nav)
  } finally {
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
  }
})

test("failed manual Older requests navigate to the real page but automatic failures do not", async () => {
  const originalError = console.error
  console.error = () => {}
  fetchReply = async () => { throw new Error("Network unavailable") }
  navigatedTo = null
  try {
    const { controller } = olderReader()
    let prevented = false
    await controller.loadOlder({ preventDefault() { prevented = true } })
    assert.equal(prevented, true)
    assert.equal(navigatedTo, "https://example.test/threads?page=2#comments")

    navigatedTo = null
    await olderReader().controller.loadOlder()
    assert.equal(navigatedTo, null)
  } finally {
    fetchReply = async () => ({ ok: true, redirected: false, text: async () => "fragment" })
    console.error = originalError
  }
})
